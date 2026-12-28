import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/active_chat_service.dart';

void main() {
  test('dismissed error rows are still assistant error rows', () {
    expect(isAssistantErrorRole('assistant_error'), isTrue);
    expect(isAssistantErrorRole('assistant_error_dismissed'), isTrue);
    expect(isAssistantErrorRole('assistant'), isFalse);
    expect(isAssistantErrorRole('user'), isFalse);
    expect(isAssistantErrorRole(null), isFalse);
  });
}
