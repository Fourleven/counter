import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/connection.dart';
import 'package:hermes_android/core/services/connectivity_truth.dart';
import 'package:hermes_android/core/services/connection_status.dart';

import 'support/fake_connection_link.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final truth = ConnectivityTruthService.instance;

  test('one failed REST probe on a cold-start link stays reconnecting', () {
    const id = 'cold-start-rest-grace';
    final registry = ConnectionStatusRegistry.instance..reset();
    final link = FakeConnectionLink();
    registry.bind(id, link);
    link.change(() => link.linkReconnectAt = DateTime(2026));

    truth.reportRest(id, reachable: false);
    registry.reportRest(id, reachable: false);
    expect(
      truth.stateFor(id, embedded: false),
      ConnectivityTruthState.reconnecting,
    );

    truth.reportRest(id, reachable: false);
    expect(truth.stateFor(id, embedded: false), ConnectivityTruthState.offline);
    registry.reset();
  });

  group('resume boundary', () {
    test('a fresh REST proof after resume clears reconnecting', () async {
      const id = 'resume-rest-proof';
      truth.reportRest(id, reachable: true);
      expect(truth.stateFor(id, embedded: false), ConnectivityTruthState.online);

      truth.reportResume();
      expect(
        truth.stateFor(id, embedded: false),
        ConnectivityTruthState.reconnecting,
      );

      await Future<void>.delayed(const Duration(milliseconds: 2));
      truth.reportRest(id, reachable: true);
      expect(truth.stateFor(id, embedded: false), ConnectivityTruthState.online);
    });

    test('a single REST failure after startup is reconnecting, not offline', () {
      const id = 'cold-start-single-rest-fail';
      truth.reportSuccess(id, source: 'test');
      truth.reportRest(id, reachable: false);
      expect(
        truth.stateFor(id, embedded: false),
        ConnectivityTruthState.reconnecting,
      );
      truth.reportRest(id, reachable: false);
      expect(
        truth.stateFor(id, embedded: false),
        ConnectivityTruthState.offline,
      );
    });

    test('a REST proof from before the resume boundary does not count', () {
      const id = 'resume-stale-rest';
      truth.reportRest(id, reachable: true);
      expect(truth.stateFor(id, embedded: false), ConnectivityTruthState.online);
      truth.reportResume();
      expect(
        truth.stateFor(id, embedded: false),
        ConnectivityTruthState.reconnecting,
      );
    });
  });

  group('embedded direct route', () {
    SavedConnection embedded(ConnectionRouteMode mode, {String id = 'emb-direct'}) => SavedConnection(
      id: id,
      label: 'emb',
      host: '127.0.0.1',
      port: 9119,
      apiKey: '',
      embeddedTargetHost: '100.64.0.10',
      embeddedTargetPort: 9119,
      routeMode: mode,
    );

    tearDown(() => setAutoDirect('emb-direct', false));

    test('auto + direct dials the target instead of loopback', () {
      final conn = embedded(ConnectionRouteMode.auto);
      setAutoDirect('emb-direct', false);
      expect(conn.baseUrl, 'http://127.0.0.1:9119');
      expect(conn.dashboardClientHost, '127.0.0.1');
      expect(conn.dashboardClientPort, 9119);

      setAutoDirect('emb-direct', true);
      expect(conn.baseUrl, 'http://100.64.0.10:9119');
      expect(conn.dashboardClientHost, '100.64.0.10');
      expect(conn.dashboardClientPort, 9119);
    });

    test('directOnly dials the target regardless of auto', () {
      final conn = embedded(ConnectionRouteMode.directOnly);
      setAutoDirect('emb-direct', false);
      expect(conn.dashboardClientHost, '100.64.0.10');
      expect(conn.baseUrl, 'http://100.64.0.10:9119');
    });

    test('auto direct is per connection', () {
      final a = embedded(ConnectionRouteMode.auto, id: 'auto-a');
      final b = embedded(ConnectionRouteMode.auto, id: 'auto-b');
      setAutoDirect('auto-a', true);
      expect(a.baseUrl, 'http://100.64.0.10:9119');
      expect(b.baseUrl, 'http://127.0.0.1:9119');
      setAutoDirect('auto-a', false);
      expect(a.baseUrl, 'http://127.0.0.1:9119');
    });

    test('preferEmbedded keeps the loopback proxy', () {
      final conn = embedded(ConnectionRouteMode.preferEmbedded);
      setAutoDirect('emb-direct', true);
      expect(conn.dashboardClientHost, '127.0.0.1');
      expect(conn.baseUrl, 'http://127.0.0.1:9119');
    });
  });
}
