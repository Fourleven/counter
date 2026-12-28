import 'package:flutter/foundation.dart';

/// Central platform checks for Counter.
///
/// Feature code should call these getters (or a semantic capability built on
/// them) instead of importing `dart:io` and checking `Platform.is*` directly.
bool get isOhosPlatform =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.ohos;
