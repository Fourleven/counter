import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keyboard type for a secret field (password / API key / token).
///
/// On HarmonyOS the engine maps `TextInputType.visiblePassword` to
/// `inputMethod.TextInputType.VISIBLE_PASSWORD`, the numeric type ArkUI uses
/// for `InputType.Password`, and the system then raises its secure keyboard
/// for the field. Other platforms keep the caller's type: on Android
/// `visiblePassword` would tell the IME the text is visible and let it
/// suggest or learn the secret.
TextInputType? secureKeyboardType(TextInputType? explicit) {
  if (explicit != null) return explicit;
  if (defaultTargetPlatform == TargetPlatform.ohos) {
    return TextInputType.visiblePassword;
  }
  return null;
}

/// PIN keypad: on HarmonyOS `visiblePassword` is what raises the system
/// secure keyboard; elsewhere the numeric pad stays.
TextInputType securePinKeyboardType() =>
    defaultTargetPlatform == TargetPlatform.ohos
    ? TextInputType.visiblePassword
    : TextInputType.number;
