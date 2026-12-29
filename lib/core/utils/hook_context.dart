// SPDX-License-Identifier: GPL-3.0-only
// SPDX-FileCopyrightText: Copyright (c) 2026 Fourleven Studio
/// The `pre_llm_call` hook (`~/.hermes/hooks/persona-and-skill-inject.py`)
/// appends its context to the user message the platform stores: a persona
/// block that starts with `【人设·已加载】` and, after it, a one-line skill
/// hint that starts with `【技能提示·自动】`. They are the model's, not the
/// person's. This is the presentation lens for them: the bubble keeps the
/// text the person wrote, and the blocks go to a folded chip.
library;

const String personaHookMarker = '【人设·已加载】';
const String skillHookMarker = '【技能提示·自动】';
const String ponytailHookLabel = 'Ponytail';
final RegExp _ponytailHeader = RegExp(
  r'^PONYTAIL MODE (?:ACTIVE — level: (?:lite|full|ultra)|OFF)\s*$',
);

/// Envelope any `pre_llm_call` hook can wrap its context in:
/// `<hook-context title="…">…</hook-context>`. The title is the chip label.
final RegExp hookContextEnvelope = RegExp(
  r'''<hook-context(?:\s+title="([^"]*)")?>([\s\S]*?)</hook-context>''',
);

/// Empty label for a block without its own title: the UI picks the localized
/// fallback (`chatContextGeneric` / `chatContextMemory` / `chatContextPlugin`).
const String genericHookLabel = '';

enum HookContextKind { persona, skill, hook, memory, plugin }

class HookContextBlock {
  const HookContextBlock({
    required this.kind,
    required this.text,
    required this.label,
  });

  final HookContextKind kind;

  /// The block exactly as the stored message carries it.
  final String text;

  /// The marker without its brackets: «人设·已加载», «技能提示·自动».
  final String label;
}

/// A user turn split into what the person wrote and the hook blocks to fold.
class HookContextSplit {
  const HookContextSplit({required this.visible, required this.blocks});

  final String visible;
  final List<HookContextBlock> blocks;
}

/// Splits [text] at the hook markers. Without any marker [visible] is [text]
/// itself, byte for byte. A persona block runs until the next hook marker or
/// the end of the text; a skill hint is its own line. Generic
/// `<hook-context title="…">…</hook-context>` envelopes are lifted out first
/// and keep their own title as the chip label.
HookContextSplit splitHookContext(String text) {
  final blocks = <HookContextBlock>[];
  var rest = text;
  if (rest.contains('<hook-context')) {
    final matches = hookContextEnvelope.allMatches(rest).toList();
    if (matches.isNotEmpty) {
      for (final match in matches) {
        final title = (match.group(1) ?? '').trim();
        final body = (match.group(2) ?? '').trim();
        if (body.isEmpty) continue;
        blocks.add(
          HookContextBlock(
            kind: HookContextKind.hook,
            text: body,
            label: title.isEmpty ? genericHookLabel : title,
          ),
        );
      }
      rest = rest.replaceAll(hookContextEnvelope, '').trimRight();
    }
  }
  if (!rest.contains(personaHookMarker) &&
      !rest.contains(skillHookMarker) &&
      !rest.split('\n').any((line) => _ponytailHeader.hasMatch(line.trim()))) {
    return HookContextSplit(visible: rest, blocks: blocks);
  }
  final lines = rest.split('\n');
  final kept = <String>[];
  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    final trimmed = line.trimLeft();
    if (_ponytailHeader.hasMatch(trimmed)) {
      final start = i;
      i++;
      while (i < lines.length) {
        final next = lines[i].trimLeft();
        if (next.startsWith(personaHookMarker) ||
            next.startsWith(skillHookMarker) ||
            _ponytailHeader.hasMatch(next)) {
          break;
        }
        i++;
      }
      blocks.add(
        HookContextBlock(
          kind: HookContextKind.hook,
          text: lines.sublist(start, i).join('\n').trimRight(),
          label: ponytailHookLabel,
        ),
      );
      continue;
    }
    if (trimmed.startsWith(personaHookMarker)) {
      final start = i;
      i++;
      while (i < lines.length) {
        final next = lines[i].trimLeft();
        if (next.startsWith(personaHookMarker) ||
            next.startsWith(skillHookMarker)) {
          break;
        }
        i++;
      }
      blocks.add(
        HookContextBlock(
          kind: HookContextKind.persona,
          text: lines.sublist(start, i).join('\n').trimRight(),
          label: genericHookLabel,
        ),
      );
      continue;
    }
    if (trimmed.startsWith(skillHookMarker)) {
      blocks.add(
        HookContextBlock(
          kind: HookContextKind.skill,
          text: line.trimRight(),
          label: genericHookLabel,
        ),
      );
      i++;
      continue;
    }
    kept.add(line);
    i++;
  }
  return HookContextSplit(visible: kept.join('\n').trimRight(), blocks: blocks);
}

/// [text] without the hook blocks; a text without markers comes back as is.
String withoutHookContext(String text) => splitHookContext(text).visible;

/// The hook blocks a stored user message carries, in order.
List<HookContextBlock> hookContextBlocks(String text) =>
    splitHookContext(text).blocks;
