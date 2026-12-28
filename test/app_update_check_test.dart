import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/app_update_check.dart';

void main() {
  test('numeric version comparison', () {
    expect(compareAppVersions('1.5.0', '1.4.9'), 1);
    expect(compareAppVersions('1.5.0', '1.5.0'), 0);
    expect(compareAppVersions('1.4.4', '1.5.0'), -1);
    expect(compareAppVersions('1.5.1', '1.5'), 1);
  });
}
