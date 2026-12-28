import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/agent_notice_center.dart';

void main() {
  final center = AgentNoticeCenter.instance;
  setUp(center.clearForTesting);

  const backend = 'conn\u0001default';

  test('a session-scoped clear only drops that session claim', () {
    center.claim('credits.depleted', backend: backend, owner: 'session-a');
    center.claim('credits.depleted', backend: backend, owner: 'session-b');

    center.release('credits.depleted', backend: backend, owner: 'session-a');
    expect(center.ownerCountForTesting('credits.depleted'), 1);

    center.release('credits.depleted', backend: backend, owner: 'session-b');
    expect(center.ownerCountForTesting('credits.depleted'), 0);
  });

  test('an account-scoped clear drops only that backend claims', () {
    center.claim('credits.depleted', backend: backend, owner: 'session-a');
    center.claim('credits.depleted', backend: backend, owner: 'session-b');
    center.claim(
      'credits.depleted',
      backend: 'other\u0001default',
      owner: 'session-a',
    );

    center.releaseBackend('credits.depleted', backend: backend);
    expect(center.ownerCountForTesting('credits.depleted'), 1);
    expect(
      center.showingForTesting('credits.depleted'),
      isFalse,
      reason: 'no handle was registered; the center must not throw',
    );
  });

  test('withdraw forgets every claim of the key', () {
    center.claim('k', backend: backend, owner: 's');
    center.withdraw('k');
    expect(center.ownerCountForTesting('k'), 0);
  });
}
