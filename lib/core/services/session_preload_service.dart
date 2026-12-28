import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cold_start_store.dart';
import 'connection_manager.dart';
import 'switch_diagnostics.dart';
import 'tsnet_auto.dart';

class PreloadProgress {
  const PreloadProgress({
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.failed = 0,
    this.canceled = false,
  });

  final bool running;
  final int done;
  final int total;
  final int failed;
  final bool canceled;

  PreloadProgress copyWith({
    bool? running,
    int? done,
    int? total,
    int? failed,
    bool? canceled,
  }) => PreloadProgress(
    running: running ?? this.running,
    done: done ?? this.done,
    total: total ?? this.total,
    failed: failed ?? this.failed,
    canceled: canceled ?? this.canceled,
  );
}

/// Fills the existing encrypted [ColdStartStore] with the newest rows of the
/// recent chats after a connection becomes usable. It is deliberately
/// best-effort: one failed chat never blocks the rest, and it never deletes a
/// stored tail on failure.
class SessionPreloadService {
  SessionPreloadService._();

  static final SessionPreloadService instance = SessionPreloadService._();

  final ValueNotifier<PreloadProgress> progress =
      ValueNotifier<PreloadProgress>(const PreloadProgress());

  bool _running = false;
  final Map<String, int> _doneStamp = {};
  final Map<String, int> _retryUntil = {};
  final Set<String> _largeReported = {};
  static const _stampKeyPrefix = 'preload_session_stamp_v1_';
  static const _retryKeyPrefix = 'preload_session_retry_v1_';

  Future<Map<String, int>> _loadIntMap(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is num)
            entry.key as String: (entry.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, int>> _loadStamps(String connectionId) =>
      _loadIntMap('$_stampKeyPrefix$connectionId');

  Future<Map<String, int>> _loadRetryUntil(String connectionId) =>
      _loadIntMap('$_retryKeyPrefix$connectionId');

  Future<void> _saveRetryUntil(
    String connectionId,
    Map<String, int> retryUntil,
  ) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      retryUntil.removeWhere((_, until) => until <= now);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_retryKeyPrefix$connectionId',
        jsonEncode(retryUntil),
      );
    } catch (_) {
      // Retry backoff is a throttle, not correctness state.
    }
  }

  Future<void> _saveStamps(String connectionId, Map<String, int> stamps) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (stamps.length > 400) {
        final keep = stamps.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        stamps = Map.fromEntries(keep.take(400));
      }
      await prefs.setString(
        '$_stampKeyPrefix$connectionId',
        jsonEncode(stamps),
      );
    } catch (_) {
      // A metadata write failure only causes an extra future fetch.
    }
  }

  bool get running => _running;

  Future<void> preload({
    required SavedConnection conn,
    required String profile,
    required List<Session> sessions,
    required ColdStartStore store,
  }) async {
    final settings = store.settings;
    if (_running ||
        settings == null ||
        settings.preloadDays <= 0 ||
        !settings.messages) {
      return;
    }
    final embedded =
        conn.isEmbedded ||
        (conn.onDeviceLoopback && conn.kind == InstanceKind.tailscale);
    if (embedded) {
      final auto = TsnetAutoService.instance;
      if (auto.rechecking.value ||
          auto.hermesReachable.value == false ||
          !auto.status.tunnelHealthy) {
        return;
      }
    }
    final days = settings.preloadDays;
    final cutoffSeconds =
        DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch /
        1000;
    final candidates = sessions
        .where(
          (s) =>
              s.listsAsOwnRow &&
              !s.archived &&
              s.id.isNotEmpty &&
              s.lastActivityAt >= cutoffSeconds,
        )
        .take(settings.maxChats)
        .toList(growable: false);
    if (candidates.isEmpty) return;
    _running = true;
    try {
      final stamps = await _loadStamps(conn.id);
      final retryUntil = await _loadRetryUntil(conn.id);
      // Home calls preload after every successful refresh. If nothing changed
      // (same stamps, tail still cached, earlier failures still backed off),
      // return without starting a run and without writing start/done logs.
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      var hasWork = false;
      for (final session in candidates) {
        final key = '$profile::${session.id}';
        final stamp = (session.updatedAt ?? session.startedAt).toInt();
        if ((retryUntil[key] ?? 0) > nowMs) continue;
        if (stamps[key] != stamp) {
          hasWork = true;
          break;
        }
        if (!await store.hasTail(
          connectionId: conn.id,
          profile: profile,
          storedSessionId: session.id,
        )) {
          hasWork = true;
          break;
        }
      }
      if (!hasWork) return;
      var done = 0;
      var failed = 0;
      progress.value = PreloadProgress(total: candidates.length, done: 0);
      SwitchDiagnostics.record('preload.start', {
        'connection': conn.id,
        'days': days,
        'total': candidates.length,
      });
      final client = DashboardClient.lazy(conn);
      var next = 0;

      Future<void> worker() async {
        while (true) {
          final index = next++;
          if (index >= candidates.length) return;
          final session = candidates[index];
          final stamp = (session.updatedAt ?? session.startedAt).toInt();
          final key = '$profile::${session.id}';
          final runKey = '${conn.id}:$key';
          if (_retryUntil[key] != null &&
              _retryUntil[key]! > DateTime.now().millisecondsSinceEpoch) {
            done++;
            progress.value = progress.value.copyWith(done: done);
            continue;
          }
          final savedRetry = retryUntil[key];
          if (savedRetry != null &&
              savedRetry > DateTime.now().millisecondsSinceEpoch) {
            done++;
            progress.value = progress.value.copyWith(done: done);
            continue;
          }
          if (_doneStamp[runKey] == stamp && stamps[key] == stamp) {
            done++;
            progress.value = progress.value.copyWith(done: done);
            continue;
          }
          try {
            if (stamps[key] == stamp &&
                await store.hasTail(
                  connectionId: conn.id,
                  profile: profile,
                  storedSessionId: session.id,
                )) {
              _doneStamp[runKey] = stamp;
              done++;
              progress.value = progress.value.copyWith(done: done);
              continue;
            }
            final page = await client.getSessionMessagesPage(
              session.id,
              profile: profile,
              limit: 80,
              offset: 0,
              inlineImages: false,
              maxBodyBytes: 512 * 1024,
            );
            retryUntil.remove(key);
            if (page.messages.isNotEmpty) {
              await store.saveTail(
                connectionId: conn.id,
                profile: profile,
                storedSessionId: session.id,
                routeSessionId: session.id,
                aliases: {session.id},
                newestFirst: page.messages.reversed.toList(growable: false),
              );
              _doneStamp[runKey] = stamp;
              stamps[key] = stamp;
            }
          } catch (error) {
            final type = '${error.runtimeType}';
            if (type == 'SessionTranscriptTooLargeException') {
              // Too large for the preload cap: it will not shrink on the next
              // home refresh. Stamp it as skipped permanently so it is never
              // fetched again until the session itself changes.
              stamps[key] = stamp;
              _doneStamp[runKey] = stamp;
              _largeReported.add(runKey);
              retryUntil.remove(key);
              SwitchDiagnostics.record('preload.session_skipped', {
                'connection': conn.id,
                'error': type,
              });
            } else {
              failed++;
              // Do not let a slow chat hammer the same proxy on every home
              // refresh; it competes with the active chat.
              final until = DateTime.now()
                  .add(const Duration(minutes: 5))
                  .millisecondsSinceEpoch;
              _retryUntil[key] = until;
              retryUntil[key] = until;
              SwitchDiagnostics.record('preload.session_failed', {
                'connection': conn.id,
                'error': type,
              });
            }
          } finally {
            done++;
            progress.value = progress.value.copyWith(
              done: done,
              failed: failed,
            );
          }
        }
      }

      try {
        await worker();
      } finally {
        client.close();
        await _saveStamps(conn.id, stamps);
        await _saveRetryUntil(conn.id, retryUntil);
        progress.value = PreloadProgress(
          done: done,
          total: candidates.length,
          failed: failed,
        );
        SwitchDiagnostics.record('preload.done', {
          'connection': conn.id,
          'done': done,
          'total': candidates.length,
          'failed': failed,
        });
      }
    } finally {
      _running = false;
    }
  }
}
