import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import 'notifications/notification_strings.dart' show resolveNotificationLang;
import 'switch_diagnostics.dart';

/// Keeps the OHOS app process alive while a Counter connection is active.
///
/// HarmonyOS freezes background apps. A `DATA_TRANSFER` continuous task makes
/// the system keep the UIAbility's processes alive, but its live-view progress
/// must be refreshed before 10 minutes. We start it as soon as an active
/// connection exists (including cold start), refresh progress every 4 minutes,
/// and stop it when no connection is active. If the user removes the system
/// notification (reason `cancel:...`), we do not immediately re-request it.
class ConnectionKeepAliveService with WidgetsBindingObserver {
  ConnectionKeepAliveService._();

  static final ConnectionKeepAliveService instance =
      ConnectionKeepAliveService._();

  static const MethodChannel _channel = MethodChannel(
    'hermes/connection_keepalive',
  );
  static const Duration progressEvery = Duration(minutes: 4);

  ValueNotifier<String?>? _activeId;
  bool _bound = false;
  bool _running = false;
  bool _startInFlight = false;
  bool _userCanceledThisForeground = false;
  int _progress = 1;
  Timer? _progressTimer;
  Timer? _retryTimer;
  String? _lastError;
  String _keepAliveText = 'Counter';

  /// Text of the running chat turn(s), shown in the live view instead of the
  /// plain keep-alive line while a chat works.
  final Map<String, String> _turnLines = {};
  DateTime _lastTurnPush = DateTime.fromMillisecondsSinceEpoch(0);

  String get _liveViewText =>
      _turnLines.isNotEmpty ? _turnLines.values.last : _keepAliveText;

  /// The live row of the chat turn [key] changed: null when it is over.
  /// Pushes the system live view right away (at most every 2 s).
  void setTurnLine(String key, String? line) {
    if (line == null || line.isEmpty) {
      if (_turnLines.remove(key) == null) return;
    } else {
      if (_turnLines[key] == line) return;
      _turnLines[key] = line;
    }
    if (!_running) return;
    final now = DateTime.now();
    if (now.difference(_lastTurnPush) < const Duration(seconds: 2)) return;
    _lastTurnPush = now;
    unawaited(() async {
      try {
        await _channel.invokeMethod<bool>('update', {
          'title': 'Counter',
          'text': _liveViewText,
          'progress': _progress,
        });
      } catch (_) {
        // Missing channel (not OHOS) or a dead engine: the next tick retries.
      }
    }());
  }

  bool get running => _running;

  void bind(ValueNotifier<String?> activeId) {
    if (_bound) return;
    _bound = true;
    _activeId = activeId;
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler(_onNativeCall);
    activeId.addListener(_onActiveChanged);
    _onActiveChanged();
  }

  void _onActiveChanged() {
    final id = _activeId?.value;
    if (id == null || id.isEmpty) {
      unawaited(_stop('no_active_connection'));
      return;
    }
    unawaited(_ensureStarted());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _userCanceledThisForeground = false;
      if (_activeId?.value != null && _activeId!.value!.isNotEmpty) {
        unawaited(_ensureStarted());
      }
    }
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'ended') {
      final reason = (call.arguments is Map)
          ? '${(call.arguments as Map)['reason'] ?? ''}'
          : '';
      _running = false;
      _progressTimer?.cancel();
      _progressTimer = null;
      SwitchDiagnostics.record('keepalive.ended', {'reason': reason});
      // Removing the notification is an explicit user stop; wait for the next
      // foreground instead of re-requesting immediately. A system cancel
      // (timeout / policy) retries only after a pause, never in a tight loop.
      if (reason == 'cancel:1') {
        _userCanceledThisForeground = true;
      } else if (reason == 'cancel:2') {
        _scheduleRetry(const Duration(seconds: 60));
      } else if (_activeId?.value != null && _activeId!.value!.isNotEmpty) {
        _scheduleRetry(const Duration(seconds: 20));
      }
    }
    return null;
  }

  Future<void> _ensureStarted() async {
    if (_running || _startInFlight || _userCanceledThisForeground) return;
    final id = _activeId?.value;
    if (id == null || id.isEmpty) return;
    _startInFlight = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final s = lookupStrings(
        Locale(resolveNotificationLang(prefs.getString('app_locale'))),
      );
      _keepAliveText = s.keepaliveActive;
      final ok = await _channel.invokeMethod<bool>('start', {
        'title': 'Counter',
        'text': _liveViewText,
      });
      if (ok == true) {
        _running = true;
        _progress = 1;
        _lastError = null;
        SwitchDiagnostics.record('keepalive.start', {'connection': id});
        _progressTimer?.cancel();
        _progressTimer = Timer.periodic(progressEvery, (_) => _tick());
      } else {
        SwitchDiagnostics.record('keepalive.start_refused', {'connection': id});
        _scheduleRetry();
      }
    } on MissingPluginException {
      // Not an OHOS build.
    } catch (e) {
      final msg = '$e';
      if (msg != _lastError) {
        _lastError = msg;
        SwitchDiagnostics.record('keepalive.start_failed', {
          'connection': id,
          'error': msg.length > 200 ? msg.substring(0, 200) : msg,
        });
      }
      _scheduleRetry();
    } finally {
      _startInFlight = false;
    }
  }

  Future<void> _tick() async {
    if (!_running) return;
    // Never let the 10-minute DATA_TRANSFER progress deadline expire.
    _progress = _progress >= 95 ? 1 : _progress + 1;
    try {
      final still = await _channel.invokeMethod<bool>('update', {
        'title': 'Counter',
        'text': _liveViewText,
        'progress': _progress,
      });
      SwitchDiagnostics.record('keepalive.tick', {
        'progress': _progress,
        'ok': still,
      });
      if (still == false) {
        _running = false;
        _progressTimer?.cancel();
        _progressTimer = null;
        _scheduleRetry();
      }
    } catch (_) {
      // The JS handler may be dead after a process hiccup; retry via timer.
    }
  }

  void _scheduleRetry([Duration delay = const Duration(seconds: 20)]) {
    if (_retryTimer?.isActive ?? false) return;
    final id = _activeId?.value;
    if (id == null || id.isEmpty) return;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_activeId?.value == id && !_running) unawaited(_ensureStarted());
    });
  }

  Future<void> _stop(String reason) async {
    _progressTimer?.cancel();
    _progressTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (!_running) return;
    _running = false;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
    SwitchDiagnostics.record('keepalive.stop', {'reason': reason});
  }
}
