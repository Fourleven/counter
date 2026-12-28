import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/connection.dart';

void main() {
  test('embedded target survives a map round trip', () {
    final conn = SavedConnection(
      id: 'embedded-cloud',
      label: '我的电脑',
      host: '127.0.0.1',
      port: 9119,
      apiKey: '',
      dashboardUrl: 'http://127.0.0.1:9119',
      onDeviceLoopback: true,
      kind: InstanceKind.tailscale,
      embeddedTargetHost: '100.64.2.3',
      embeddedTargetPort: 9119,
    );

    final restored = SavedConnection.fromMap(conn.toMap());

    expect(restored.isEmbedded, isTrue);
    expect(restored.embeddedTargetHost, '100.64.2.3');
    expect(restored.embeddedTargetPort, 9119);
    expect(restored.kind, InstanceKind.tailscale);
  });

  test('ordinary loopback connections are not embedded', () {
    final conn = SavedConnection(
      id: 'local',
      label: 'Local',
      host: '127.0.0.1',
      port: 9119,
      apiKey: '',
      onDeviceLoopback: true,
      kind: InstanceKind.tailscale,
    );

    expect(conn.isEmbedded, isFalse);
  });
}
