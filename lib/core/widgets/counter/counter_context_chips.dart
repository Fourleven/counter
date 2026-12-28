import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../design/hicons.dart';
import '../../theme/app_theme.dart';
import '../../theme/hermes_tokens.dart';
import '../../utils/hook_context.dart';
import 'counter_chat_chrome.dart';

/// Iconos semánticos del bloque de contexto: uno por clase, no un rayo
/// repetido para todo.
IconData counterContextIcon(HookContextKind kind) => switch (kind) {
  HookContextKind.persona => HIcons.person_outline_rounded,
  HookContextKind.skill => HIcons.auto_awesome_outlined,
  HookContextKind.memory => HIcons.psychology_outlined,
  HookContextKind.plugin => HIcons.extension_outlined,
  HookContextKind.hook => HIcons.notes_rounded,
};

/// Una pila de bloques inyectados (persona, memoria, skills, plugins) al pie
/// del mensaje. Es una sola pieza de vocabulario visual: un grupo con filas
/// planas dentro, no varias cápsulas blancas compitiendo entre sí.
class CounterAttachedContextStack extends StatelessWidget {
  const CounterAttachedContextStack({
    super.key,
    required this.blocks,
    required this.disclosureKey,
  });

  final List<HookContextBlock> blocks;
  final String disclosureKey;

  @override
  Widget build(BuildContext context) {
    if (blocks.isEmpty) return const SizedBox.shrink();
    if (blocks.length == 1) {
      return CounterHookContextChip(
        block: blocks.single,
        disclosureKey: '$disclosureKey:single',
      );
    }
    return CounterAttachedContextGroup(
      blocks: blocks,
      disclosureKey: '$disclosureKey:group',
    );
  }
}

class CounterAttachedContextGroup extends StatefulWidget {
  const CounterAttachedContextGroup({
    super.key,
    required this.blocks,
    required this.disclosureKey,
  });

  final List<HookContextBlock> blocks;
  final String disclosureKey;

  @override
  State<CounterAttachedContextGroup> createState() =>
      _CounterAttachedContextGroupState();
}

class _CounterAttachedContextGroupState
    extends State<CounterAttachedContextGroup> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _open = CounterDisclosureMemory.read(widget.disclosureKey);
  }

  @override
  void didUpdateWidget(covariant CounterAttachedContextGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.disclosureKey != widget.disclosureKey) {
      _open = CounterDisclosureMemory.read(widget.disclosureKey);
    }
  }

  void _toggle() {
    setState(() {
      _open = !_open;
      CounterDisclosureMemory.write(widget.disclosureKey, _open);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.hermes;
    final s = Strings.of(context);
    final label = s.chatContextGroup('${widget.blocks.length}');
    final counts = <String, int>{};
    for (final b in widget.blocks) {
      final k = '${b.kind}:${b.label}';
      counts[k] = (counts[k] ?? 0) + 1;
    }
    return _CounterContextShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            excludeSemantics: true,
            label: label,
            child: GestureDetector(
              key: const ValueKey('attached-context-group'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        HIcons.layers_outlined,
                        size: 14,
                        color: colors.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: HermesType.supportSize,
                            fontWeight: FontWeight.w500,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _open
                            ? HIcons.expand_less_rounded
                            : HIcons.expand_more_rounded,
                        size: 15,
                        color: colors.textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Divider(
                    height: 1,
                    thickness: 0.5,
                    color: colors.divider.withValues(alpha: 0.45),
                  ),
                  for (var i = 0; i < widget.blocks.length; i++)
                    CounterHookContextChip(
                      block: widget.blocks[i],
                      disclosureKey:
                          '${widget.disclosureKey}:item:$i:${widget.blocks[i].label}',
                      embedded: true,
                      showDivider: i > 0,
                      duplicateIndex:
                          (counts['${widget.blocks[i].kind}:${widget.blocks[i].label}'] ?? 0) > 1
                          ? i
                          : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class CounterHookContextChip extends StatefulWidget {
  const CounterHookContextChip({
    super.key,
    required this.block,
    required this.disclosureKey,
    this.embedded = false,
    this.showDivider = true,
    this.duplicateIndex,
  });

  final HookContextBlock block;
  final String disclosureKey;
  final bool embedded;
  final bool showDivider;
  final int? duplicateIndex;

  @override
  State<CounterHookContextChip> createState() =>
      _CounterHookContextChipState();
}

class _CounterHookContextChipState extends State<CounterHookContextChip> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _open = CounterDisclosureMemory.read(widget.disclosureKey);
  }

  @override
  void didUpdateWidget(covariant CounterHookContextChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.disclosureKey != widget.disclosureKey) {
      _open = CounterDisclosureMemory.read(widget.disclosureKey);
    }
  }

  void _toggle() {
    setState(() {
      _open = !_open;
      CounterDisclosureMemory.write(widget.disclosureKey, _open);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    final s = Strings.of(context);
    final block = widget.block;
    final label = switch (block.kind) {
      HookContextKind.persona => s.chatContextPersona,
      HookContextKind.skill => s.chatContextSkill,
      HookContextKind.memory => s.chatContextMemory,
      HookContextKind.plugin => s.chatContextPlugin,
      HookContextKind.hook when block.label.isEmpty => s.chatContextGeneric,
      _ => block.label,
    };
    final bytes = utf8.encode(block.text).length;
    final size = _formatBytes(bytes);
    final duplicateKey = widget.duplicateIndex == null
        ? 'hook-context-chip-$label'
        : 'hook-context-chip-$label-${widget.duplicateIndex}';
    final header = Semantics(
      button: true,
      excludeSemantics: true,
      label: '$label · $size',
      child: GestureDetector(
        key: ValueKey(duplicateKey),
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  counterContextIcon(block.kind),
                  size: 14,
                  color: colors.textTertiary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: HermesType.supportSize,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  size,
                  style: TextStyle(
                    fontSize: HermesType.captionSize,
                    color: colors.textTertiary,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  _open
                      ? HIcons.expand_less_rounded
                      : HIcons.expand_more_rounded,
                  size: 15,
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final body = _open
        ? Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Container(
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surfaceVariant.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  block.text,
                  style: TextStyle(
                    fontSize: HermesType.supportSize,
                    height: 1.4,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          )
        : null;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [header, ?body],
    );
    if (!widget.embedded) {
      return _CounterContextShell(child: content);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.embedded && widget.showDivider)
          Divider(
            height: 1,
            thickness: 0.5,
            color: colors.divider.withValues(alpha: 0.35),
            indent: 10,
            endIndent: 10,
          ),
        content,
      ],
    );
  }
}

class _CounterContextShell extends StatelessWidget {
  const _CounterContextShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceVariant.withValues(alpha: 0.52),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.divider.withValues(alpha: 0.45),
          width: 0.6,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(kb >= 10 ? 0 : 1)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(mb >= 10 ? 0 : 1)} MB';
}
