import 'dart:ffi';
import 'dart:isolate';
import 'dart:convert';

import 'package:ffi/ffi.dart';

/// Thin FFI binding to `libhermes_tsnet.so` (Go + tailscale.com/tsnet).
///
/// The library is only the transport probe: it starts a userspace tailnet
/// node, opens a loopback TCP forward to one remote host:port, and reports
/// status. It does not create a system VPN.
class TsnetFfi {
  static const _libraryName = 'libhermes_tsnet.so';

  static DynamicLibrary _open() {
    Object? last;
    for (final candidate in const [
      _libraryName,
      '/data/storage/el1/bundle/libs/arm64/libhermes_tsnet.so',
    ]) {
      try {
        return DynamicLibrary.open(candidate);
      } catch (e) {
        last = e;
      }
    }
    throw StateError('Failed to load $_libraryName: $last');
  }

  static Future<int> start({
    required String authKey,
    required String controlUrl,
    required String hostname,
    required String stateDir,
    required String targetHost,
    required int targetPort,
  }) {
    return Isolate.run(
      () => _startSync(
        authKey: authKey,
        controlUrl: controlUrl,
        hostname: hostname,
        stateDir: stateDir,
        targetHost: targetHost,
        targetPort: targetPort,
      ),
    );
  }

  static int _startSync({
    required String authKey,
    required String controlUrl,
    required String hostname,
    required String stateDir,
    required String targetHost,
    required int targetPort,
  }) {
    final lib = _open();
    final fn = lib
        .lookupFunction<
          Int32 Function(
            Pointer<Utf8>,
            Pointer<Utf8>,
            Pointer<Utf8>,
            Pointer<Utf8>,
            Pointer<Utf8>,
            Int32,
          ),
          int Function(
            Pointer<Utf8>,
            Pointer<Utf8>,
            Pointer<Utf8>,
            Pointer<Utf8>,
            Pointer<Utf8>,
            int,
          )
        >('HermesTsnetStart');
    final auth = authKey.toNativeUtf8();
    final control = controlUrl.toNativeUtf8();
    final host = hostname.toNativeUtf8();
    final dir = stateDir.toNativeUtf8();
    final target = targetHost.toNativeUtf8();
    try {
      return fn(auth, control, host, dir, target, targetPort);
    } finally {
      malloc.free(auth);
      malloc.free(control);
      malloc.free(host);
      malloc.free(dir);
      malloc.free(target);
    }
  }

  static Future<void> stop() => Isolate.run(_stopSync);

  static Future<int> startDirectProxy({
    required String targetHost,
    required int targetPort,
  }) {
    return Isolate.run(() => _startDirectProxySync(targetHost, targetPort));
  }

  static int _startDirectProxySync(String targetHost, int targetPort) {
    final lib = _open();
    final fn = lib
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Int32),
          int Function(Pointer<Utf8>, int)
        >('HermesDirectProxyStart');
    final target = targetHost.toNativeUtf8();
    try {
      return fn(target, targetPort);
    } finally {
      malloc.free(target);
    }
  }

  static Future<void> stopDirectProxy() => Isolate.run(_stopDirectProxySync);

  static void _stopDirectProxySync() {
    final lib = _open();
    final fn = lib.lookupFunction<Int32 Function(), int Function()>(
      'HermesDirectProxyStop',
    );
    fn();
  }

  static Future<int> setTarget({
    required String targetHost,
    required int targetPort,
  }) {
    return Isolate.run(() => _setTargetSync(targetHost, targetPort));
  }

  static int _setTargetSync(String targetHost, int targetPort) {
    final lib = _open();
    final fn = lib
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Int32),
          int Function(Pointer<Utf8>, int)
        >('HermesTsnetSetTarget');
    final target = targetHost.toNativeUtf8();
    try {
      return fn(target, targetPort);
    } finally {
      malloc.free(target);
    }
  }

  static void _stopSync() {
    final lib = _open();
    final fn = lib.lookupFunction<Int32 Function(), int Function()>(
      'HermesTsnetStop',
    );
    fn();
  }

  static Future<TsnetStatus> status() async {
    final raw = await Isolate.run(_statusSync);
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return TsnetStatus.fromJson(decoded);
    }
    return const TsnetStatus();
  }

  /// Forces the native side to read the live backend status now (foreground
  /// resume) instead of waiting for its background ticker.
  static Future<void> refreshStatus() => Isolate.run(_refreshStatusSync);

  static void _refreshStatusSync() {
    final lib = _open();
    final fn = lib.lookupFunction<Int32 Function(), int Function()>(
      'HermesTsnetRefresh',
    );
    fn();
  }

  static String _statusSync() {
    final lib = _open();
    final statusFn = lib
        .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
          'HermesTsnetStatus',
        );
    final freeFn = lib
        .lookupFunction<
          Void Function(Pointer<Utf8>),
          void Function(Pointer<Utf8>)
        >('HermesTsnetFreeString');
    final p = statusFn();
    try {
      return p.toDartString();
    } finally {
      freeFn(p);
    }
  }
}

class TsnetStatus {
  final String phase;
  final int localPort;
  final String proxyMode;
  final String proxyUser;
  final String proxyPass;
  final String targetHost;
  final int targetPort;
  final String nodeIP;
  final String lastError;
  final List<String> selfIPs;
  final String selfDNSName;
  final String selfHostName;
  final String tailnetName;
  final String magicDNSSuffix;
  final List<TsnetPeer> peers;
  final String backendState;
  final List<String> health;
  final List<String> healthBlocking;
  final bool selfOnline;
  final int lastStatusAt;

  const TsnetStatus({
    this.phase = '',
    this.localPort = 0,
    this.proxyMode = '',
    this.proxyUser = '',
    this.proxyPass = '',
    this.targetHost = '',
    this.targetPort = 0,
    this.nodeIP = '',
    this.lastError = '',
    this.selfIPs = const [],
    this.selfDNSName = '',
    this.selfHostName = '',
    this.tailnetName = '',
    this.magicDNSSuffix = '',
    this.peers = const [],
    this.backendState = '',
    this.health = const [],
    this.healthBlocking = const [],
    this.selfOnline = false,
    this.lastStatusAt = 0,
  });

  factory TsnetStatus.fromJson(Map<String, dynamic> json) => TsnetStatus(
    phase: (json['phase'] as String?) ?? '',
    localPort: (json['localPort'] as num?)?.toInt() ?? 0,
    proxyMode: (json['proxyMode'] as String?) ?? '',
    proxyUser: (json['proxyUser'] as String?) ?? '',
    proxyPass: (json['proxyPass'] as String?) ?? '',
    targetHost: (json['targetHost'] as String?) ?? '',
    targetPort: (json['targetPort'] as num?)?.toInt() ?? 0,
    nodeIP: (json['nodeIP'] as String?) ?? '',
    lastError: (json['lastError'] as String?) ?? '',
    selfIPs: _stringList(json['selfIPs']),
    selfDNSName: (json['selfDNSName'] as String?) ?? '',
    selfHostName: (json['selfHostName'] as String?) ?? '',
    tailnetName: (json['tailnetName'] as String?) ?? '',
    magicDNSSuffix: (json['magicDNSSuffix'] as String?) ?? '',
    backendState: (json['backendState'] as String?) ?? '',
    health: _stringList(json['health']),
    healthBlocking: json.containsKey('healthBlocking')
        ? _stringList(json['healthBlocking'])
        : _blockingHealth(_stringList(json['health'])),
    selfOnline: json['selfOnline'] == true,
    lastStatusAt: (json['lastStatusAt'] as num?)?.toInt() ?? 0,
    peers:
        (json['peers'] as List?)
            ?.whereType<Map>()
            .map(
              (e) => TsnetPeer.fromJson(
                e.map((key, value) => MapEntry('$key', value)),
              ),
            )
            .toList(growable: false) ??
        const [],
  );

  bool get isRunning => localPort > 0 && phase == 'running';

  /// The native node started and its backend still reports a usable state.
  /// This is stricter than [isRunning]: a phase left as `running` by the
  /// startup flow (or inherited from before an OS freeze) is not enough.
  /// The native node is in the tailnet and its backend still reports a
  /// usable state. Unlike [tunnelHealthy] this does not require the local
  /// forward to exist yet: the first-run flow lists peers before any target
  /// has been chosen, so localPort is legitimately 0 at that point.
  bool get nodeJoined {
    // Native reports `degraded` when a non-blocking warning is present (for
    // example the OHOS DNS-config warning) while the backend is still Running
    // and the node has its address. Treat that as joined; a real failure
    // carries a blocking health entry or a non-Running backend.
    if (phase != 'running' && phase != 'degraded') return false;
    if (backendState.isEmpty) return true; // old native library / tests
    if (backendState != 'Running' || healthBlocking.isNotEmpty) {
      return false;
    }
    // A freshly registered tsnet node can report selfOnline=false while it
    // already has its tailnet address and is reachable. Do not hide peers or
    // block the first connection just because that flag lags behind.
    final hasSelfAddress = nodeIP.isNotEmpty || selfIPs.isNotEmpty;
    if (!selfOnline && !hasSelfAddress) return false;
    if (lastStatusAt <= 0) return false;
    final age = DateTime.now().millisecondsSinceEpoch - lastStatusAt;
    return age >= 0 && age < 30000;
  }

  /// The local forward is also open and the node status is fresh.
  bool get tunnelHealthy => nodeJoined && localPort > 0;

  bool get directProxy => proxyMode == 'direct';

  /// The node joined the tailnet; a local forward may not exist yet.
  bool get nodeReady => nodeJoined && proxyMode != 'direct';

  static List<String> _stringList(Object? value) {
    if (value is! List) return const [];
    return value.whereType<String>().toList(growable: false);
  }

  /// OHOS does not expose its DNS configuration to Tailscale; the daemon
  /// reports that as a Health entry even while the tunnel is Running. Those
  /// platform-capability warnings are not tunnel failures.
  static List<String> _blockingHealth(List<String> health) {
    return health
        .where((item) {
          final lower = item.toLowerCase();
          return !lower.contains('getting os base config is not supported') &&
              !lower.contains(
                'failed to fetch the dns configuration of your device',
              );
        })
        .toList(growable: false);
  }
}

class TsnetPeer {
  final String id;
  final String hostName;
  final String dnsName;
  final List<String> tailscaleIPs;
  final String os;
  final bool online;
  final bool active;
  final List<String> tags;

  const TsnetPeer({
    this.id = '',
    this.hostName = '',
    this.dnsName = '',
    this.tailscaleIPs = const [],
    this.os = '',
    this.online = false,
    this.active = false,
    this.tags = const [],
  });

  factory TsnetPeer.fromJson(Map<String, dynamic> json) => TsnetPeer(
    id: (json['id'] as String?) ?? '',
    hostName: (json['hostName'] as String?) ?? '',
    dnsName: (json['dnsName'] as String?) ?? '',
    tailscaleIPs: TsnetStatus._stringList(json['tailscaleIps']),
    os: (json['os'] as String?) ?? '',
    online: json['online'] == true,
    active: json['active'] == true,
    tags: TsnetStatus._stringList(json['tags']),
  );

  String get displayName {
    if (hostName.isNotEmpty) return hostName;
    if (dnsName.isNotEmpty) return dnsName;
    if (tailscaleIPs.isNotEmpty) return tailscaleIPs.first;
    return id;
  }

  /// The first IPv4 tailnet address, or an empty string.
  String get ipv4 {
    for (final ip in tailscaleIPs) {
      if (!ip.contains(':') && ip.startsWith('100.')) return ip;
    }
    return tailscaleIPs.isEmpty ? '' : tailscaleIPs.first;
  }

  bool get canConnect => ipv4.isNotEmpty;

  /// Nodes left behind by the old probe builds. They stay registered in the
  /// tailnet after the probe is gone, so the picker hides them by default.
  bool get isLegacyProbe =>
      hostName.startsWith('hermes-ohos-probe') ||
      dnsName.startsWith('hermes-ohos-probe');
}
