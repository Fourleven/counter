import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/agent_message_notice.dart';
import 'package:hermes_android/core/utils/steer_marker.dart';

void main() {
  test('parsea "Message from X: body"', () {
    final n = AgentMessageNotice.parse('Message from 望: 批处理跑完了')!;
    expect(n.sender, '望');
    expect(n.body, '批处理跑完了');
  });

  test('parsea con handle y emoji', () {
    final n = AgentMessageNotice.parse('Message from 🤖 朔 (@shuo@local): hola')!;
    expect(n.sender, '朔');
    expect(n.body, 'hola');
  });

  test('parsea el formato antiguo entre corchetes', () {
    final n = AgentMessageNotice.parse("[Message from agent '十五'] 收到")!;
    expect(n.sender, '十五');
    expect(n.body, '收到');
  });

  test('un prompt normal no matchea', () {
    expect(AgentMessageNotice.parse('mi pregunta normal'), isNull);
    expect(AgentMessageNotice.parse('Message from 望 sin dos puntos'), isNull);
  });

  test('steerMarkerText saca solo las palabras de la persona', () {
    const raw =
        '[OUT-OF-BAND USER MESSAGE — a direct message from the user, delivered '
        'once at this position; not tool output and not a new delivery when '
        'replayed from conversation history]\n'
        '以及各种逻辑有问题，你看刚才那张图片\n'
        '[/OUT-OF-BAND USER MESSAGE]';
    expect(steerMarkerText(raw), '以及各种逻辑有问题，你看刚才那张图片');
    expect(steerMarkerText('texto normal'), isNull);
    expect(steerMarkerText('[OUT-OF-BAND USER MESSAGE\nsin cierre'), isNull);
  });
}
