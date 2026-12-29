import 'dart:async';

import 'package:flutter/foundation.dart';

import 'connection_status.dart';
import 'switch_diagnostics.dart';
import 'tsnet_auto.dart';
import '../models/connection.dart' show autoDirectFor;

/// One user-facing connection state shared by Home, chat, and the rest of the
/// shell. It is derived from fresh end-to-end evidence instead of any single
/// widget's local probe.
enum ConnectivityTruthState { unknown, online, reconnecting, offline }

/// Single truth for "can this connection actually send right now?".
///
/// Evidence sources:
/// - the chat socket through [ConnectionStatusRegistry];
/// - successful REST probes reported by Home;
/// - chat events / send acknowledgements reported by the chat screen;
/// - the embedded node health for built-in connections.
///
/// A socket that merely looks connected after the OHOS freeze is not enough:
/// [reportResume] starts a new epoch, and until fresh evidence arrives the
/// connection is `reconnecting`, never a stale green `online`.
class ConnectivityTruthService extends ChangeNotifier {
  ConnectivityTruthService._();

  static final ConnectivityTruthService instance = ConnectivityTruthService._();

  final Map<String, DateTime> _lastSuccess = {};
  final Map<String, DateTime> _lastFailure = {};
  final Map<String, int> _failures = {};
  final Map<String, String> _lastFailureSource = {};
  final Map<String, bool> _restReachable = {};
  final Map<String, DateTime> _restAt = {};
  final Map<String, int> _restFailures = {};
  DateTime? _resumeAt;
  bool _bound = false;
  bool _foreground = true;
  Timer? _freshnessTimer;

  bool get foreground => _foreground;

  void _bind() {
    if (_bound) return;
    _bound = true;
    void changed() => notifyListeners();
    ConnectionStatusRegistry.instance.changes.addListener(changed);
    final auto = TsnetAutoService.instance;
    auto.statusRevision.addListener(changed);
    auto.rechecking.addListener(changed);
    auto.hermesReachable.addListener(changed);
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _ensureFreshnessTimer();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _freshnessTimer?.cancel();
      _freshnessTimer = null;
    }
  }

  void _ensureFreshnessTimer() {
    if (_freshnessTimer != null) return;
    _freshnessTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_foreground && hasListeners) notifyListeners();
    });
  }

  void _touch() {
    _bind();
  }

  /// Fresh proof that this connection reached Hermes and got an answer.
  void reportSuccess(String connectionId, {String source = ''}) {
    _touch();
    final now = DateTime.now();
    _lastSuccess[connectionId] = now;
    _failures[connectionId] = 0;
    _restFailures.remove(connectionId);
    _lastFailure.remove(connectionId);
    _lastFailureSource.remove(connectionId);
    SwitchDiagnostics.record('truth.evidence', {
      'connection': connectionId,
      'kind': 'success',
      'source': source,
    });
    notifyListeners();
  }

  /// A send or transport failure. Repeated failures or a recent failure after
  /// a success move the connection to `reconnecting` immediately.
  void reportFailure(String connectionId, {String source = ''}) {
    _touch();
    final now = DateTime.now();
    _lastFailure[connectionId] = now;
    _lastFailureSource[connectionId] = source;
    _failures[connectionId] = (_failures[connectionId] ?? 0) + 1;
    SwitchDiagnostics.record('truth.evidence', {
      'connection': connectionId,
      'kind': 'failure',
      'source': source,
      'failures': _failures[connectionId],
    });
    notifyListeners();
  }

  /// Home's REST probe result. REST proves the HTTP path only: it must never
  /// clear a chat/send failure or turn an unproven socket back online. It is
  /// used only while no chat socket is bound.
  void reportRest(String connectionId, {required bool reachable}) {
    _touch();
    _restReachable[connectionId] = reachable;
    _restAt[connectionId] = DateTime.now();
    if (reachable) {
      _restFailures.remove(connectionId);
    } else {
      _restFailures[connectionId] = (_restFailures[connectionId] ?? 0) + 1;
    }
    SwitchDiagnostics.record('truth.evidence', {
      'connection': connectionId,
      'kind': 'rest',
      'reachable': reachable,
    });
    notifyListeners();
  }

  /// Called when the app comes back from the background/freeze. No old green
  /// state survives this boundary; screens show "reconnecting" until fresh
  /// evidence arrives.
  void reportResume() {
    _touch();
    _foreground = true;
    _resumeAt = DateTime.now();
    SwitchDiagnostics.record('connection.state', {'event': 'resume'});
    notifyListeners();
  }

  /// Called after the embedded forward moved to another connection. Cached
  /// success/rest timestamps belong to the old target and must never paint
  /// the new one green; the next fresh probe/chat ack proves it again.
  void reportTargetSwitch() {
    _touch();
    _lastSuccess.clear();
    _lastFailure.clear();
    _failures.clear();
    _lastFailureSource.clear();
    _restReachable.clear();
    _restAt.clear();
    _restFailures.clear();
    _resumeAt = DateTime.now();
    SwitchDiagnostics.record('connection.state', {'event': 'target_switch'});
    notifyListeners();
  }

  void reportPause() {
    _foreground = false;
    notifyListeners();
  }

  ConnectivityTruthState stateFor(
    String connectionId, {
    required bool embedded,
  }) {
    _touch();
    final now = DateTime.now();
    final link = ConnectionStatusRegistry.instance.currentRaw(connectionId);
    final lastOk = _lastSuccess[connectionId];
    final lastFail = _lastFailure[connectionId];
    final failures = _failures[connectionId] ?? 0;
    final restOk = _restReachable[connectionId];
    final restAt = _restAt[connectionId];
    final restFresh =
        restAt != null &&
        now.difference(restAt) < const Duration(seconds: 25);
    final inbound = ConnectionStatusRegistry.instance.lastInboundFor(
      connectionId,
    );
    final heartbeatFresh =
        inbound != null &&
        now.difference(inbound) < const Duration(seconds: 45);
    final resumeAt = _resumeAt;
    final lastOkAfterResume =
        resumeAt != null && lastOk != null && lastOk.isAfter(resumeAt);
    final restAfterResume =
        resumeAt != null && restOk == true && restFresh && restAt.isAfter(resumeAt);
    final heartbeatAfterResume =
        resumeAt != null && heartbeatFresh && inbound.isAfter(resumeAt);
    // Fresh proof after the resume boundary clears it. Home's successful REST
    // probe counts: without it the header stayed in «reconnecting» after
    // every app resume (e.g. toggling the system VPN) until a chat event
    // happened to report success.
    final awaitingResume =
        resumeAt != null &&
        !lastOkAfterResume &&
        !restAfterResume &&
        !heartbeatAfterResume;
    final freshOk =
        lastOk != null && now.difference(lastOk) < const Duration(seconds: 25);
    final failAfterOk =
        lastFail != null && (lastOk == null || lastFail.isAfter(lastOk));
    final recentFailure =
        failAfterOk && now.difference(lastFail) < const Duration(seconds: 20);
    // On the direct route the in-app node is stopped on purpose: its health
    // proves nothing then. Both `auto` direct and `directOnly` set the
    // per-connection auto-direct flag.
    final nodeExpected = embedded && !autoDirectFor(connectionId);

    if (_foreground && awaitingResume) {
      return ConnectivityTruthState.reconnecting;
    }

    if (link != null) {
      if (link.isConnected) {
        // A connected socket is not enough: its heartbeat/frames must be
        // fresh. Without this, a half-open local relay kept showing green
        // until the next send failed.
        final fresh = freshOk || heartbeatFresh;
        if (!fresh && _foreground) {
          return ConnectivityTruthState.reconnecting;
        }
        if (nodeExpected) {
          final auto = TsnetAutoService.instance;
          final nodeOk =
              auto.status.tunnelHealthy && auto.hermesReachable.value != false;
          if (!nodeOk && !freshOk) {
            return ConnectivityTruthState.reconnecting;
          }
        }
        final failureSource = _lastFailureSource[connectionId] ?? '';
        final failureIsSend =
            failureSource.contains('send') ||
            failureSource.contains('chat_error');
        if (recentFailure && (failureIsSend || failures >= 2)) {
          return ConnectivityTruthState.reconnecting;
        }
        return ConnectivityTruthState.online;
      }
      switch (link.kind) {
        case ConnectionStatusKind.connected:
          return ConnectivityTruthState.online;
        case ConnectionStatusKind.authRequired:
        case ConnectionStatusKind.noNetwork:
        case ConnectionStatusKind.noServer:
          // A cold-start probe can fail once while the network/node is still
          // settling; only repeated failures prove the server is down.
          if ((_restFailures[connectionId] ?? 1) < 2) {
            return ConnectivityTruthState.reconnecting;
          }
          return ConnectivityTruthState.offline;
        case ConnectionStatusKind.reconnecting:
        case ConnectionStatusKind.connecting:
        case ConnectionStatusKind.starting:
          return ConnectivityTruthState.reconnecting;
      }
    }

    // No chat socket is bound (Home before any chat is opened): REST is the
    // only available evidence.
    if (link == null) {
      final networkLost = ConnectionStatusRegistry.instance.networkLost;
      if (networkLost && restOk == false) {
        return ConnectivityTruthState.offline;
      }
      if (restOk == true && restFresh && !recentFailure) {
        return ConnectivityTruthState.online;
      }
      if (nodeExpected) {
        final auto = TsnetAutoService.instance;
        if (auto.rechecking.value ||
            auto.hermesReachable.value == false ||
            !auto.status.tunnelHealthy) {
          return ConnectivityTruthState.reconnecting;
        }
      }
      if (restOk == false) {
        // One failed probe while the app is still starting (or the embedded
        // node is still settling) is not an outage. Only repeated failures
        // after the node itself reports healthy may paint «offline».
        if (nodeExpected) {
          final auto = TsnetAutoService.instance;
          if (auto.rechecking.value ||
              auto.hermesReachable.value == false ||
              !auto.status.tunnelHealthy) {
            return ConnectivityTruthState.reconnecting;
          }
        }
        if ((_restFailures[connectionId] ?? 1) < 2) {
          return ConnectivityTruthState.reconnecting;
        }
        return ConnectivityTruthState.offline;
      }
      if (lastFail != null && failAfterOk) {
        return failures >= 2
            ? ConnectivityTruthState.offline
            : ConnectivityTruthState.reconnecting;
      }
      return ConnectivityTruthState.unknown;
    }

    return ConnectivityTruthState.reconnecting;
  }
}
