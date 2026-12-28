// SPDX-License-Identifier: GPL-3.0-only
// SPDX-FileCopyrightText: Copyright (c) 2026 Fourleven Studio
import 'package:shared_preferences/shared_preferences.dart';

/// `SharedPreferences.getDouble` casts the cached value straight to `double?`.
/// On HarmonyOS the platform hands a whole stored number back as `int` (an
/// 8.0 comes back as 8), so that cast throws
/// `type 'int' is not a subtype of type 'double?'`. Read the boxed value and
/// accept any `num` instead.
extension SharedPreferencesNumbers on SharedPreferences {
  double? getDoubleNumber(String key) {
    final value = get(key);
    return value is num ? value.toDouble() : null;
  }
}
