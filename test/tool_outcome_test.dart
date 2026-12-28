import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/tool_outcome.dart';

void main() {
  test('cancelled structured status is cancelled, not failed', () {
    expect(
      toolOutcomeForEvent({
        'result': {'status': 'cancelled', 'error': 'interrupted'},
      }),
      'cancelled',
    );
  });

  test('structured denied is denied', () {
    expect(
      toolOutcomeForEvent({
        'result': {'status': 'denied'},
      }),
      'denied',
    );
    expect(
      toolOutcomeForEvent({
        'result': {'error_type': 'approval_denied'},
      }),
      'denied',
    );
  });

  test('free-text permission denied is a failure, never a user denial', () {
    expect(
      toolOutcomeForEvent({
        'result': {'error': 'permission denied'},
      }),
      'failed',
    );
  });

  test('error flag / success false / exit_code stay failures', () {
    expect(toolOutcomeForEvent({'error': true}), 'failed');
    expect(
      toolOutcomeForEvent({
        'result': {'success': false},
      }),
      'failed',
    );
    expect(
      toolOutcomeForEvent({
        'result': {'exit_code': 1},
      }),
      'failed',
    );
  });

  test('plain successful result is completed', () {
    expect(
      toolOutcomeForEvent({
        'result': {'ok': true, 'output': 'hola'},
      }),
      'completed',
    );
  });
}
