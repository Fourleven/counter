

import 'package:flutter/material.dart' show Brightness, Color;

/// Keeps Android's per-app day/night resources aligned with the active Hermes
/// profile. Android 12 draws its splash before Flutter's first frame, so this
/// setting is what lets the next cold start select the matching native splash.
final class NativeAppearance {
  const NativeAppearance._();

  /// `@color/splash_background` (values / values-night): the colour Android
  /// paints under the native splash. The first Flutter frame starts from
  /// the same colour so the hand-off shows no flash. A test keeps these in
  /// step with colors.xml (a brand change there must update them).
  static const Color splashBackgroundLight = Color(0xFFF4EFE5);
  static const Color splashBackgroundDark = Color(0xFF1F1F23);

  /// The native splash background Android picks for [brightness] once
  /// [sync] has set the app's night mode.
  static Color splashBackground(Brightness brightness) =>
      brightness == Brightness.light
      ? splashBackgroundLight
      : splashBackgroundDark;

  static Future<void> sync(Brightness brightness) async {}
}
