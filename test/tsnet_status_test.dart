import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/tsnet_auto.dart';
import 'package:hermes_android/core/services/tsnet_ffi.dart';

void main() {
  test('parses a full dashboard URL as host and port', () {
    final target = parseEmbeddedTarget('http://127.0.0.1:9119/login');

    expect(target?.host, '127.0.0.1');
    expect(target?.port, 9119);
  });

  test('parses host:port without a scheme', () {
    final target = parseEmbeddedTarget('100.64.1.2:9119', fallbackPort: 1);

    expect(target?.host, '100.64.1.2');
    expect(target?.port, 9119);
  });

  test('uses the fallback port for a bare host', () {
    final target = parseEmbeddedTarget('100.64.1.2', fallbackPort: 9119);

    expect(target?.host, '100.64.1.2');
    expect(target?.port, 9119);
  });

  test('rejects an empty target', () {
    expect(parseEmbeddedTarget('   '), isNull);
  });
  test('parses self and peer information from the native status', () {
    final status = TsnetStatus.fromJson({
      'phase': 'running',
      'localPort': 9119,
      'nodeIP': '100.66.218.42',
      'selfIPs': ['100.66.218.42'],
      'selfDNSName': 'hermes-app.example.ts.net',
      'selfHostName': 'hermes-app',
      'tailnetName': 'example.ts.net',
      'magicDNSSuffix': 'example.ts.net',
      'peers': [
        {
          'id': 'n1',
          'hostName': 'shuo',
          'dnsName': 'shuo.example.ts.net',
          'tailscaleIps': ['100.64.1.2'],
          'os': 'linux',
          'online': true,
          'active': true,
          'tags': ['tag:hermes'],
        },
        {
          'id': 'n2',
          'hostName': 'wang',
          'dnsName': 'wang.example.ts.net',
          'tailscaleIps': ['100.64.2.3'],
          'os': 'linux',
          'online': false,
          'active': false,
        },
      ],
    });

    expect(status.isRunning, isTrue);
    expect(status.tailnetName, 'example.ts.net');
    expect(status.peers, hasLength(2));
    expect(status.peers.first.displayName, 'shuo');
    expect(status.peers.first.ipv4, '100.64.1.2');
    expect(status.peers.first.online, isTrue);
    expect(status.peers.first.tags, ['tag:hermes']);
    expect(status.peers.last.canConnect, isTrue);
  });

  test('stale or degraded native status is not tunnel healthy', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    final healthy = TsnetStatus.fromJson({
      'phase': 'running',
      'localPort': 9119,
      'proxyMode': 'tsnet',
      'backendState': 'Running',
      'health': const [],
      'selfOnline': true,
      'lastStatusAt': now,
    });
    expect(healthy.tunnelHealthy, isTrue);

    final warning = TsnetStatus.fromJson({
      'phase': 'running',
      'localPort': 9119,
      'proxyMode': 'tsnet',
      'backendState': 'Running',
      'health': const [
        'Tailscale failed to fetch the DNS configuration of your device: '
            'getting OS base config is not supported',
        'getting OS base config is not supported',
      ],
      'selfOnline': true,
      'lastStatusAt': now,
    });
    expect(warning.tunnelHealthy, isTrue);

    final degraded = TsnetStatus.fromJson({
      'phase': 'running',
      'localPort': 9119,
      'proxyMode': 'tsnet',
      'backendState': 'Running',
      'health': const ['derp unreachable'],
      'selfOnline': true,
      'lastStatusAt': now,
    });
    expect(degraded.tunnelHealthy, isFalse);

    final stale = TsnetStatus.fromJson({
      'phase': 'running',
      'localPort': 9119,
      'proxyMode': 'tsnet',
      'backendState': 'Running',
      'health': const [],
      'selfOnline': true,
      'lastStatusAt': now - 60000,
    });
    expect(stale.tunnelHealthy, isFalse);

    final stopped = TsnetStatus.fromJson({
      'phase': 'running',
      'localPort': 9119,
      'proxyMode': 'tsnet',
      'backendState': 'Stopped',
      'health': const [],
      'selfOnline': false,
      'lastStatusAt': now,
    });
    expect(stopped.tunnelHealthy, isFalse);
  });

  test('chooses the IPv4 tailnet address before an IPv6 one', () {
    const peer = TsnetPeer(
      hostName: 'shuo',
      tailscaleIPs: ['fd7a:115c:a1e0::1', '100.64.1.2'],
    );

    expect(peer.ipv4, '100.64.1.2');
  });

  test('a peer without an address cannot be selected', () {
    const peer = TsnetPeer(hostName: 'offline', tailscaleIPs: []);

    expect(peer.canConnect, isFalse);
  });
}
