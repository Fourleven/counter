import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/widgets/counter/counter_chat_chrome.dart';

void main() {
  test('disclosure memory keeps state by key', () {
    CounterDisclosureMemory.clearForTests();
    expect(CounterDisclosureMemory.read('m1'), isFalse);
    CounterDisclosureMemory.write('m1', true);
    expect(CounterDisclosureMemory.read('m1'), isTrue);
    expect(CounterDisclosureMemory.read('m2'), isFalse);
    CounterDisclosureMemory.write('m1', false);
    expect(CounterDisclosureMemory.read('m1'), isFalse);
  });
}
