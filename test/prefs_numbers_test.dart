import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/prefs_numbers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('getDoubleNumber acepta un entero: OHOS devuelve 8 por 8.0', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'font': 8,
      'ratio': 0.5,
      'text': 'x',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDoubleNumber('font'), 8.0);
    expect(prefs.getDoubleNumber('ratio'), 0.5);
    expect(prefs.getDoubleNumber('text'), isNull);
    expect(prefs.getDoubleNumber('missing'), isNull);
  });
}
