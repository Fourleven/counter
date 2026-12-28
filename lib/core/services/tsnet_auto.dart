import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_storage.dart';
import 'shared_gateway_pool.dart';
import 'switch_diagnostics.dart';
import 'tsnet_ffi.dart';
import 'webview_proxy.dart';

/// A Hermes host parsed from whatever the person typed: a bare host, a
/// `host:port`, or a full `http://host:port/...` URL. The native node needs
/// only the host; the port stays separate.
class EmbeddedTarget {
  const EmbeddedTarget(this.host, this.port);

  final String host;
  final int port;
}

/// How the app reaches a saved Hermes endpoint.
/// Embedded connections always use the app node; direct/SSH connections use
/// the system network and never start the node.

EmbeddedTarget? parseEmbeddedTarget(String raw, {int? fallbackPort}) {
  var text = raw.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'http://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final port = uri.hasPort ? uri.port : fallbackPort ?? 0;
  if (port < 1 || port > 65535) return null;
  return EmbeddedTarget(uri.host, port);
}

/// Keeps the embedded tailnet node alive for the app lifetime.
///
/// The node has no system VPN and only opens `127.0.0.1:9119`, forwarded to
/// the saved target. It is started after the first frame when the user has
/// enabled it, and re-checked when the app returns to the foreground.
class TsnetAutoService with WidgetsBindingObserver {
  TsnetAutoService._();

  static final TsnetAutoService instance = TsnetAutoService._();

  static const String _enabledKey = 'tsnet_autostart';
  static const String _controlKey = 'tsnet_control_url';
  static const String _hostnameKey = 'tsnet_hostname';
  static const String _targetHostKey = 'tsnet_target_host';
  static const String _targetPortKey = 'tsnet_target_port';
  static const String _secretName = 'tsnet_auth_key';

  final SecureStorage _secure = SecureStorage();

  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _starting = false;
  bool _enabled = false;
  bool _pausedForDirect = false;

  String _authKey = '';
  String _controlUrl = '';
  String _hostname = 'hermes-app';
  String _targetHost = '';
  int _targetPort = 9119;
  Future<void> _targetQueue = Future<void>.value();
  TsnetStatus status = const TsnetStatus();

  /// Bumped whenever a foreground revalidation finishes, so screens can
  /// repaint from the verified status instead of a stale `running` phase.
  final ValueNotifier<int> statusRevision = ValueNotifier<int>(0);

  /// True while a foreground end-to-end revalidation is in flight.
  final ValueNotifier<bool> rechecking = ValueNotifier<bool>(false);
  final ValueNotifier<bool?> hermesReachable = ValueNotifier<bool?>(null);
  Future<bool>? _revalidateFlight;
  bool _restartingNode = false;
  DateTime _nextRestartAllowed = DateTime.fromMillisecondsSinceEpoch(0);
  int _restartFailures = 0;

  bool get enabled => _enabled;
  bool get hasAuthKey => _authKey.isNotEmpty;
  String get authKey => _authKey;
  String get controlUrl => _controlUrl;
  String get hostname => _hostname;
  String get targetHost => _targetHost;
  int get targetPort => _targetPort;

  Future<void> initialize(SharedPreferences prefs) async {
    if (_initialized) return;
    _initialized = true;
    _prefs = prefs;
    _enabled = prefs.getBool(_enabledKey) ?? false;
    _controlUrl = prefs.getString(_controlKey) ?? '';
    _hostname = prefs.getString(_hostnameKey) ?? 'hermes-app';
    final savedTarget = prefs.getString(_targetHostKey) ?? '';
    _targetPort = prefs.getInt(_targetPortKey) ?? 9119;
    final parsedTarget = savedTarget.isEmpty
        ? null
        : parseEmbeddedTarget(savedTarget, fallbackPort: _targetPort);
    _targetHost = parsedTarget?.host ?? '';
    _targetPort = parsedTarget?.port ?? _targetPort;
    try {
      _authKey = (await _secure.readAppSecret(_secretName)) ?? '';
    } on Object {
      // Secure storage can be unavailable before the first unlock. The probe
      // stays off until the user starts it from Settings.
    }
    WidgetsBinding.instance.addObserver(this);
    Timer.periodic(const Duration(seconds: 20), (_) => _tick());
    if (_enabled && _authKey.isNotEmpty) {
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
        unawaited(_autoStart());
      });
    }
  }

  Future<void> _autoStart() async {
    if (_targetHost.isEmpty) {
      await startNode();
    } else {
      await ensureRoute(targetHost: _targetHost, targetPort: _targetPort);
    }
  }

  Future<void> configure({
    required String authKey,
    required String controlUrl,
    required String hostname,
    required String targetHost,
    required int targetPort,
    bool enabled = true,
  }) async {
    _authKey = authKey.trim();
    _controlUrl = controlUrl.trim();
    _hostname = hostname.trim().isEmpty ? 'hermes-app' : hostname.trim();
    final rawTarget = targetHost.trim();
    final parsed = rawTarget.isEmpty
        ? null
        : parseEmbeddedTarget(rawTarget, fallbackPort: targetPort);
    _targetHost = parsed?.host ?? rawTarget;
    _targetPort = parsed?.port ?? targetPort;
    _enabled = enabled;
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setBool(_enabledKey, enabled);
      await prefs.setString(_controlKey, _controlUrl);
      await prefs.setString(_hostnameKey, _hostname);
      await prefs.setString(_targetHostKey, _targetHost);
      await prefs.setInt(_targetPortKey, _targetPort);
    }
    try {
      await _secure.writeAppSecret(_secretName, _authKey);
    } on Object {
      // The node can still run this session; only auto-start after a restart
      // will be unavailable.
    }
    if (enabled) {
      await refresh();
      if (_targetHost.isEmpty) {
        await startNode();
      } else {
        await ensureRoute(targetHost: _targetHost, targetPort: _targetPort);
      }
    } else {
      await stop(disableAuto: true);
    }
  }

  /// Points the built-in node at the active Hermes endpoint before the active
  /// connection is published.
  ///
  /// Embedded connections always use the app node. The system VPN is a
  /// separate device and must not silently take over this profile: the route
  /// is a property of the connection type, not of whether the phone has a VPN.
  Future<int> ensureRoute({
    required String targetHost,
    required int targetPort,
  }) {
    final completer = Completer<int>();
    _targetQueue = _targetQueue.then((_) async {
      try {
        completer.complete(await _applyRoute(targetHost, targetPort));
      } on Object catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<int> _applyRoute(String targetHost, int targetPort) async {
    final parsed = parseEmbeddedTarget(targetHost, fallbackPort: targetPort);
    if (parsed == null) return -4;
    _pausedForDirect = false;
    await refresh();
    if (status.proxyMode == 'tsnet' &&
        status.targetHost == parsed.host &&
        status.targetPort == parsed.port &&
        status.tunnelHealthy) {
      _nudgeConnections();
      return status.localPort;
    }
    return _startNodeTarget(parsed);
  }

  Future<int> _startNodeTarget(EmbeddedTarget target) async {
    _targetHost = target.host;
    _targetPort = target.port;
    await TsnetFfi.stopDirectProxy();
    if (_authKey.isEmpty) return -3;
    await refresh();
    if (status.nodeReady) {
      final port = await TsnetFfi.setTarget(
        targetHost: _targetHost,
        targetPort: _targetPort,
      );
      await refresh();
      if (port > 0) _nudgeConnections();
      return port;
    }
    return startNow();
  }

  /// Stops the built-in node while a direct/SSH connection is active. The
  /// saved auth key and target stay in place; switching back to an embedded
  /// connection starts the node again.
  Future<void> pauseForDirect() async {
    if (_pausedForDirect) return;
    _pausedForDirect = true;
    try {
      await TsnetFfi.stop();
    } on Object {
      // Nothing to stop, or the native library is unavailable.
    }
    await refresh();
  }

  /// Retargets the running node without touching the saved auth key. Used by
  /// the connection switcher: every embedded SavedConnection carries its own
  /// real endpoint, and selecting it moves the single local forward there.
  /// Calls are serialized so a quick A→B→A switch cannot interleave native
  /// SetTarget calls.
  Future<int> useTarget({required String targetHost, required int targetPort}) {
    return ensureRoute(targetHost: targetHost, targetPort: targetPort);
  }

  /// Joins the tailnet without opening a local forward yet. The first-run
  /// flow uses this to list peers before the user has chosen a Hermes host.
  Future<int> startNode() async {
    if (_starting) return -2;
    if (_authKey.isEmpty) return -3;
    _pausedForDirect = false;
    _starting = true;
    try {
      await TsnetFfi.stopDirectProxy();
      await refresh();
      if (status.nodeReady) return status.localPort;
      final base = await getApplicationSupportDirectory();
      final stateDir = '${base.path}/tsnet-probe';
      final result = await TsnetFfi.start(
        authKey: _authKey,
        controlUrl: _controlUrl,
        hostname: _hostname,
        stateDir: stateDir,
        targetHost: '',
        targetPort: 0,
      );
      await refresh();
      return result;
    } on Object catch (e) {
      status = TsnetStatus(phase: 'error', lastError: '$e');
      return -1;
    } finally {
      _starting = false;
    }
  }

  Future<int> startNow() async {
    if (_targetHost.isEmpty) return startNode();
    if (_starting) return -2;
    if (_authKey.isEmpty) return -3;
    _pausedForDirect = false;
    _starting = true;
    try {
      await TsnetFfi.stopDirectProxy();
      await refresh();
      if (status.tunnelHealthy) {
        _nudgeConnections();
        return status.localPort;
      }
      final base = await getApplicationSupportDirectory();
      final stateDir = '${base.path}/tsnet-probe';
      final result = await TsnetFfi.start(
        authKey: _authKey,
        controlUrl: _controlUrl,
        hostname: _hostname,
        stateDir: stateDir,
        targetHost: _targetHost,
        targetPort: _targetPort,
      );
      await refresh();
      if (status.isRunning) _nudgeConnections();
      // -2 means the native side already had a server. It may be stuck in a
      // proxy-dial error with its listener still open; retarget it so a new
      // target (or the same one after a transient failure) gets a fresh
      // forward instead of leaving the node in `phase=error` forever.
      if (result == -2 && _targetHost.isNotEmpty) {
        final port = await TsnetFfi.setTarget(
          targetHost: _targetHost,
          targetPort: _targetPort,
        );
        await refresh();
        if (port > 0) _nudgeConnections();
        return port;
      }
      return result;
    } on Object catch (e) {
      status = TsnetStatus(phase: 'error', lastError: '$e');
      return -1;
    } finally {
      _starting = false;
    }
  }

  /// Fresh end-to-end confirmation after the app returns from the background.
  /// The native backend state is read now, then the local forward is asked for
  /// a real HTTP answer. Only this result may restore an “online” label.
  Future<bool> revalidate({bool showRechecking = true}) {
    final flight = _revalidateFlight;
    if (flight != null) return flight;
    late final Future<bool> next;
    next = _revalidate(showRechecking: showRechecking).whenComplete(() {
      if (identical(_revalidateFlight, next)) _revalidateFlight = null;
    });
    _revalidateFlight = next;
    return next;
  }

  Future<bool> _revalidate({bool showRechecking = true}) async {
    if (!_enabled || _pausedForDirect) return false;
    if (showRechecking) rechecking.value = true;
    try {
      await TsnetFfi.refreshStatus();
      await refresh();
      if (!status.tunnelHealthy && _needsNodeRestart(status)) {
        SwitchDiagnostics.record('connection.recover', {
          'phase': status.phase,
          'backendState': status.backendState,
          'healthBlocking': status.healthBlocking,
        });
        await _restartNodeForHealth();
      }
      if (!status.tunnelHealthy) {
        hermesReachable.value = false;
        SwitchDiagnostics.record('connection.truth', {
          'result': 'node_unhealthy',
          'phase': status.phase,
          'backendState': status.backendState,
          'selfOnline': status.selfOnline,
          'nodeIP': status.nodeIP,
          'proxyMode': status.proxyMode,
          'health': status.health,
          'healthBlocking': status.healthBlocking,
          'lastStatusAt': status.lastStatusAt,
        });
        return false;
      }
      var healthy = await _probeForwardLogin();
      if (!healthy) {
        // Native status can keep saying Running / tunnelHealthy after an
        // OHOS freeze while the userspace receive path is already dead.
        // Probe the forward for real; if it fails despite the status, rebuild
        // the node once instead of flapping reconnecting/offline forever.
        SwitchDiagnostics.record('connection.recover', {
          'reason': 'login_failed_but_status_healthy',
          'phase': status.phase,
          'backendState': status.backendState,
          'healthBlocking': status.healthBlocking,
          'lastStatusAt': status.lastStatusAt,
        });
        final restarted = await _restartNodeForHealth();
        if (restarted) {
          await refresh();
          if (status.tunnelHealthy && !_pausedForDirect) {
            healthy = await _probeForwardLogin();
          }
        }
      }
      hermesReachable.value = healthy;
      SwitchDiagnostics.record('connection.truth', {
        'result': healthy ? 'ok' : 'http_failed',
        'phase': status.phase,
        'backendState': status.backendState,
        'health': status.health,
        'healthBlocking': status.healthBlocking,
        'lastStatusAt': status.lastStatusAt,
      });
      return healthy;
    } on Object catch (error) {
      hermesReachable.value = false;
      SwitchDiagnostics.record('connection.truth', {
        'result': 'error',
        'error': '${error.runtimeType}',
        'phase': status.phase,
        'backendState': status.backendState,
        'health': status.health,
        'healthBlocking': status.healthBlocking,
        'lastStatusAt': status.lastStatusAt,
      });
      return false;
    } finally {
      if (showRechecking) rechecking.value = false;
      statusRevision.value++;
    }
  }

  /// A real HTTP answer through the local forward. Only this result may
  /// restore an “online” label.
  Future<bool> _probeForwardLogin() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3);
    try {
      final request = await client
          .getUrl(Uri.parse('http://127.0.0.1:${status.localPort}/login'))
          .timeout(const Duration(seconds: 4));
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      await response.drain<void>();
      // 2xx/3xx/401/403 all prove Hermes answered through the forward.
      return response.statusCode >= 200 && response.statusCode < 500;
    } on Object {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> refresh() async {
    final before =
        '${status.phase}|${status.backendState}|${status.healthBlocking.join(',')}';
    try {
      status = await TsnetFfi.status();
    } on Object catch (e) {
      status = TsnetStatus(phase: 'error', lastError: '$e');
    }
    final after =
        '${status.phase}|${status.backendState}|${status.healthBlocking.join(',')}';
    if (after != before) statusRevision.value++;
    unawaited(
      WebViewProxyService.sync(
        status.isRunning && !_pausedForDirect ? status.localPort : 0,
      ),
    );
  }

  bool _needsNodeRestart(TsnetStatus value) {
    if (value.phase == 'stopped') return true;
    if (value.backendState == 'Stopped' ||
        value.backendState == 'NeedsLogin' ||
        value.backendState == 'NeedsMachineAuth') {
      return true;
    }
    final health = value.healthBlocking.join(' ').toLowerCase();
    return health.contains('magicsock') ||
        health.contains('receiveipv4') ||
        health.contains('receiveipv6') ||
        health.contains('not running') ||
        health.contains('network map') ||
        health.contains('coordination server');
  }

  /// A frozen OHOS process can leave tsnet's backend state as Running while
  /// MagicSock's receive path is dead. setTarget only rebuilds the local
  /// forward, not the userspace network stack, so close and start the node
  /// again with the persisted auth key and target.
  Future<bool> _restartNodeForHealth() async {
    if (_restartingNode || _starting || !_enabled || _pausedForDirect) {
      return false;
    }
    if (_authKey.isEmpty) return false;
    if (DateTime.now().isBefore(_nextRestartAllowed)) return false;
    _restartingNode = true;
    try {
      await TsnetFfi.stop();
      await refresh();
      await startNow();
      await refresh();
      if (status.tunnelHealthy) {
        _restartFailures = 0;
        _nextRestartAllowed = DateTime.now().add(const Duration(seconds: 5));
        _nudgeConnections();
      } else {
        _noteRestartFailure();
      }
      return status.tunnelHealthy;
    } on Object catch (e) {
      _noteRestartFailure();
      SwitchDiagnostics.record('connection.recover_failed', {
        'error': '${e.runtimeType}',
      });
      return false;
    } finally {
      _restartingNode = false;
    }
  }

  void _noteRestartFailure() {
    _restartFailures = _restartFailures >= 6 ? 6 : _restartFailures + 1;
    final seconds = 5 * (1 << (_restartFailures - 1).clamp(0, 4));
    _nextRestartAllowed = DateTime.now().add(Duration(seconds: seconds));
  }

  Future<void> stop({bool disableAuto = true}) async {
    _pausedForDirect = false;
    if (disableAuto) {
      _enabled = false;
      await _prefs?.setBool(_enabledKey, false);
    }
    try {
      await TsnetFfi.stop();
    } on Object {
      // Nothing to stop, or the library is unavailable.
    }
    await refresh();
  }

  Future<void> _tick() async {
    if (!_enabled || _starting || _pausedForDirect) return;
    await refresh();
    // Do not hammer the control plane after a configuration/auth error. A
    // foreground resume or a user "start" retries once.
    if (status.tunnelHealthy) {
      _nudgeConnections();
    } else if (_needsNodeRestart(status)) {
      await _restartNodeForHealth();
    } else if (status.phase != 'error') {
      await startNow();
    }
  }

  /// The probe just became reachable: ask the pooled sockets to redial now
  /// instead of waiting for the next backoff step. No-op when no connection is
  /// open yet (the first-run flow).
  void _nudgeConnections() {
    unawaited(
      SharedGatewayPool.instance
          .probeAll(networkChanged: true)
          .catchError((Object _) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        revalidate().then((healthy) {
          if (healthy) {
            _nudgeConnections();
          } else if (_enabled && !_pausedForDirect) {
            unawaited(_tick());
          }
        }),
      );
    }
  }
}
