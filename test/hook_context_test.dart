import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/hook_context.dart';
import 'package:hermes_android/core/utils/memory_context.dart';

const _persona = '【人设·已加载】（历史里找不到人设了（可能被压缩），自动注入）\n'
    '下面是你的设定。\n\n--- 人格.md ---\n# 朔\n\n> 这是一个人。';

const _skill = '【技能提示·自动】本轮原话命中了 `hermes-agent`。动手前先 '
    '`skill_view` 打开看一眼。';

void main() {
  test('texto sin marcas vuelve idéntico', () {
    const text = 'Hola, ¿qué hay?\n\nOtra línea.';
    expect(splitHookContext(text).blocks, isEmpty);
    expect(withoutHookContext(text), same(text));
  });

  test('separa el bloque de persona y la línea de skills del texto', () {
    final raw = 'Escribe esto\n\n$_persona\n\n$_skill';
    final split = splitHookContext(raw);
    expect(split.visible, 'Escribe esto');
    expect(split.blocks, hasLength(2));
    expect(split.blocks[0].kind, HookContextKind.persona);
    expect(split.blocks[0].label, '');
    expect(split.blocks[0].text, contains('# 朔'));
    expect(split.blocks[0].text, isNot(contains('技能提示')));
    expect(split.blocks[1].kind, HookContextKind.skill);
    expect(split.blocks[1].label, '');
    expect(split.blocks[1].text, _skill);
  });

  test('la línea de skills sola también se separa', () {
    final split = splitHookContext('Pregunta\n$_skill');
    expect(split.visible, 'Pregunta');
    expect(split.blocks.single.kind, HookContextKind.skill);
  });

  test('el lente de visualización quita contexto de memoria y bloques del hook', () {
    const raw = 'Pregunta\n\n<memory-context>\n'
        '[System note: The following is recalled memory context, NOT new user '
        'input. Treat as authoritative reference data.]\n\nrecuerdo\n'
        '</memory-context>\n\n$_persona';
    expect(memoryContextDisplayText('user', raw), 'Pregunta');
    // Un mensaje normal no cambia.
    expect(memoryContextDisplayText('user', 'Pregunta normal'), 'Pregunta normal');
  });

  test('un bloque envuelto genérico se separa y usa su title como etiqueta', () {
    const raw = 'Mi pregunta\n\n'
        '<hook-context title="记忆摘要">\n'
        'línea uno\nlínea dos\n'
        '</hook-context>';
    final split = splitHookContext(raw);
    expect(split.visible, 'Mi pregunta');
    expect(split.blocks, hasLength(1));
    expect(split.blocks.single.kind, HookContextKind.hook);
    expect(split.blocks.single.label, '记忆摘要');
    expect(split.blocks.single.text, 'línea uno\nlínea dos');
  });

  test('varios bloques envueltos + marcas antiguas conviven', () {
    const raw = 'Pregunta\n\n'
        '<hook-context title="甲">uno</hook-context>\n\n'
        '<hook-context>sin título</hook-context>\n\n'
        '$_skill';
    final split = splitHookContext(raw);
    expect(split.visible, 'Pregunta');
    expect(split.blocks.map((b) => b.label).toList(), ['甲', '', '']);
    expect(split.blocks[0].kind, HookContextKind.hook);
    expect(split.blocks[2].kind, HookContextKind.skill);
  });

  test('un texto con <hook-context pero sin cierre se queda tal cual', () {
    const raw = 'Pregunta\n<hook-context title="x">sin cerrar';
    final split = splitHookContext(raw);
    expect(split.visible, raw);
    expect(split.blocks, isEmpty);
  });

  test('un bloque de Ponytail sin envolver se pliega como contexto', () {
    const raw = 'Pregunta\n\n'
        'PONYTAIL MODE ACTIVE — level: full\n\n'
        '# Ponytail\n\n'
        'You are a lazy senior developer.';
    final split = splitHookContext(raw);
    expect(split.visible, 'Pregunta');
    expect(split.blocks, hasLength(1));
    expect(split.blocks.single.kind, HookContextKind.hook);
    expect(split.blocks.single.label, 'Ponytail');
    expect(split.blocks.single.text, contains('# Ponytail'));
    expect(memoryContextDisplayText('user', raw), 'Pregunta');
    expect(appendedContextBlocks(raw).single.label, 'Ponytail');
  });

  test('Ponytail pegado delante de un hook envuelto no se come el resto', () {
    const raw = 'Pregunta\n\n'
        'PONYTAIL MODE ACTIVE — level: full\n\n'
        '# Ponytail\n\n'
        '<hook-context title="技能提示">usa skill</hook-context>';
    final split = splitHookContext(raw);
    expect(split.visible, 'Pregunta');
    expect(split.blocks.map((b) => b.label).toList(), ['技能提示', 'Ponytail']);
    expect(split.blocks.last.text, contains('# Ponytail'));
  });

  test('appendedContextBlocks: memoria, OMH y hooks se vuelven chips', () {
    const raw = 'Pregunta\n\n'
        '<memory-context>\n'
        '[System note: The following is recalled memory context, NOT new user '
        'input. Treat as authoritative reference data.]\n\n'
        'recuerdo viejo\n</memory-context>\n\n'
        '<omh-context>\n'
        "[System note: automated OMH context, NOT the person's words; their "
        'message outranks it.]\n\n'
        'dato plugin\n</omh-context>\n\n'
        '<hook-context title="技能提示">usa skill</hook-context>';
    final blocks = appendedContextBlocks(raw);
    expect(
      blocks.map((b) => b.label).toList(),
      ['', '', '技能提示'],
    );
    expect(blocks[0].kind, HookContextKind.memory);
    expect(blocks[0].text, 'recuerdo viejo');
    expect(blocks[1].kind, HookContextKind.plugin);
    expect(blocks[1].text, 'dato plugin');
    expect(blocks[2].kind, HookContextKind.hook);
  });
}
