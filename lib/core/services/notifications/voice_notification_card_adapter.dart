
/// Android-only voice notification decoration was removed with the Android
/// shell; keep a no-op surface for callers.
class VoiceNotificationCardAdapter {
  static const String channelName = 'hermes/voice_notification_card';

  static Future<bool> apply({
    required bool paused,
    required String expectedPrimaryAction,
    required String stateLabel,
    required String microphoneLabel,
    required String openHintLabel,
    required String orbDescription,
    required String durationDescription,
  }) async => false;

  static Future<void> clear() async {}

  static Future<Map<String, dynamic>> inspect() async =>
      const {'active': false};
}
