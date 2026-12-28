import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../design/hicons.dart';
import '../../theme/app_theme.dart';
import '../../theme/hermes_tokens.dart';

/// Estado de divulgación (expandido/plegado) que sobrevive a reconstrucciones
/// de la lista. Las claves son estables por mensaje (id + contenido).
abstract final class CounterDisclosureMemory {
  static final Map<String, bool> _values = <String, bool>{};
  static const int _limit = 240;

  static bool read(String key, {bool orElse = false}) =>
      _values[key] ?? orElse;

  static void write(String key, bool value) {
    if (_values.length >= _limit && !_values.containsKey(key)) {
      _values.remove(_values.keys.first);
    }
    _values[key] = value;
  }

  @visibleForTesting
  static void clearForTests() => _values.clear();
}

/// Fila de estado del transcript: icono + texto + acción compacta al lado
/// (una sola línea, sin sangría ni padding inferior propio).
class CounterInlineStatusRow extends StatelessWidget {
  const CounterInlineStatusRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.text,
    this.actions = const [],
    this.trailing,
  });

  final IconData icon;
  final Color iconColor;
  final String text;
  final List<({String label, VoidCallback onTap})> actions;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: HermesSpace.x4,
        vertical: HermesSpace.x1,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: HermesSpace.x4, color: iconColor),
          ),
          const SizedBox(width: HermesSpace.x1),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: HermesType.supportSize,
                height: 1.35,
                color: colors.textSecondary,
              ),
            ),
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: HermesSpace.x2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final action in actions)
                    CounterInlineAction(
                      label: action.label,
                      onTap: action.onTap,
                    ),
                ],
              ),
            ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Acción compacta que vive pegada al texto de una fila de estado.
class CounterInlineAction extends StatelessWidget {
  const CounterInlineAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: colors.accent,
        padding: const EdgeInsets.symmetric(horizontal: HermesSpace.x2),
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(
          fontSize: HermesType.supportSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}

/// Botón de cierre de una fila/aviso del chat, en su propia jerarquía de
/// tamaño (no se mezcla con las acciones de texto).
class CounterInlineDismiss extends StatelessWidget {
  const CounterInlineDismiss({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    final label = Strings.of(context).commonClose;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: IconButton(
        onPressed: onPressed,
        tooltip: label,
        iconSize: 16,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: Icon(HIcons.close_rounded, color: colors.textTertiary),
      ),
    );
  }
}

/// Línea persistente sobre el compositor tras un envío rechazado.
class CounterSendRefusalLine extends StatelessWidget {
  const CounterSendRefusalLine({
    super.key,
    required this.text,
    required this.onRetry,
    required this.onDismiss,
  });

  final String text;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    final s = Strings.of(context);
    return CounterInlineStatusRow(
      icon: HIcons.error_outline_rounded,
      iconColor: colors.error,
      text: text,
      actions: [(label: s.chaRetry, onTap: onRetry)],
      trailing: CounterInlineDismiss(onPressed: onDismiss),
    );
  }
}

/// Aviso de una línea tras quitar la tarjeta de error.
class CounterTurnInterruptedNotice extends StatelessWidget {
  const CounterTurnInterruptedNotice({
    super.key,
    required this.title,
    required this.hint,
    required this.icon,
    required this.color,
    this.actions = const [],
  });

  final String title;
  final String hint;
  final IconData icon;
  final Color color;
  final List<({String label, VoidCallback onTap})> actions;

  @override
  Widget build(BuildContext context) {
    return CounterInlineStatusRow(
      icon: icon,
      iconColor: color,
      text: hint.isEmpty ? title : '$title · $hint',
      actions: actions,
    );
  }
}

/// Texto de usuario largo: se pliega con un desvanecido corto y un control
/// pegado al pie de la burbuja (sin padding inferior extra).
class CounterCollapsibleUserText extends StatefulWidget {
  const CounterCollapsibleUserText({
    super.key,
    required this.child,
    required this.maxLines,
    required this.disclosureKey,
    this.textStyle,
    this.initiallyOverflows = false,
  });

  final Widget child;
  final int maxLines;
  final String disclosureKey;
  final TextStyle? textStyle;

  /// Texto largo conocido por el llamador: arranca plegado para que el primer
  /// cuadro no pinte el mensaje completo y salte al medirse.
  final bool initiallyOverflows;

  @override
  State<CounterCollapsibleUserText> createState() =>
      _CounterCollapsibleUserTextState();
}

class _CounterCollapsibleUserTextState
    extends State<CounterCollapsibleUserText> {
  final GlobalKey _contentKey = GlobalKey();
  bool _expanded = false;
  bool _overflows = false;
  bool _measured = false;
  bool _scheduled = false;
  double _limit = 0;

  @override
  void initState() {
    super.initState();
    _expanded = CounterDisclosureMemory.read(widget.disclosureKey);
    _overflows = widget.initiallyOverflows;
  }

  @override
  void didUpdateWidget(covariant CounterCollapsibleUserText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.disclosureKey != widget.disclosureKey) {
      _expanded = CounterDisclosureMemory.read(widget.disclosureKey);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final style =
        widget.textStyle ?? Theme.of(context).textTheme.bodyMedium;
    final painter = TextPainter(
      text: TextSpan(text: 'Ag', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    _limit = painter.height * widget.maxLines + 0.5;
  }

  void _scheduleMeasure() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final box = _contentKey.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final over = box.size.height > _limit;
      if (!_measured || over != _overflows) {
        setState(() {
          _measured = true;
          _overflows = over;
        });
      }
    });
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      CounterDisclosureMemory.write(widget.disclosureKey, _expanded);
    });
  }

  Widget _toggleButton(BuildContext context) {
    final strings = Strings.of(context);
    final colors = Theme.of(context).hermes;
    final label = _expanded
        ? strings.chatFoldCollapse
        : strings.chatFoldExpand;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('user-message-fold-toggle'),
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(top: 2, end: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: HermesType.supportSize,
                  fontWeight: FontWeight.w500,
                  height: 1.15,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                _expanded
                    ? HIcons.keyboard_arrow_up_rounded
                    : HIcons.keyboard_arrow_down_rounded,
                size: 16,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _scheduleMeasure();
    final content = KeyedSubtree(key: _contentKey, child: widget.child);
    if (_expanded || !_overflows) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          if (_overflows) _toggleButton(context),
        ],
      );
    }
    final lineHeight = widget.maxLines > 0
        ? _limit / widget.maxLines
        : _limit;
    final fadeStart = ((_limit - lineHeight * 1.8) / _limit).clamp(
      0.0,
      0.9,
    );
    final clipped = SizedBox(
      key: const ValueKey('user-message-fold-clip'),
      height: _limit,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: content,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: ShaderMask(
          key: const ValueKey('user-message-fold-fade'),
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0xD9FFFFFF),
              Color(0x80FFFFFF),
              Color(0x33FFFFFF),
            ],
            stops: [
              0,
              fadeStart,
              fadeStart + (1 - fadeStart) * 0.45,
              fadeStart + (1 - fadeStart) * 0.78,
              1,
            ],
          ).createShader(Offset.zero & bounds.size),
          child: clipped,
        ),
        ),
        _toggleButton(context),
      ],
    );
  }
}

class CounterUserQuotedCapsules extends StatelessWidget {
  const CounterUserQuotedCapsules({
    super.key,
    required this.quotes,
    required this.userMessage,
    required this.onJump,
    required this.disclosureKey,
  });

  final List<String> quotes;
  final Map<String, dynamic> userMessage;
  final Future<bool> Function(String quote, Map<String, dynamic> message)?
  onJump;
  final String disclosureKey;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).hermes;
    final strings = Strings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < quotes.length; index++) ...[
          if (index > 0) const SizedBox(height: 6),
          CounterUserQuotedCapsule(
            key: ValueKey('user-quoted-capsule-$index'),
            text: quotes[index],
            label: strings.chatQuoteGeneric,
            colors: colors,
            userMessage: userMessage,
            onJump: onJump,
            disclosureKey: '$disclosureKey:quote:$index',
          ),
        ],
      ],
    );
  }
}

class CounterUserQuotedCapsule extends StatefulWidget {
  const CounterUserQuotedCapsule({
    super.key,
    required this.text,
    required this.label,
    required this.colors,
    required this.userMessage,
    required this.onJump,
    required this.disclosureKey,
  });

  final String text;
  final String label;
  final HermesThemeColors colors;
  final Map<String, dynamic> userMessage;
  final Future<bool> Function(String quote, Map<String, dynamic> message)?
  onJump;
  final String disclosureKey;

  @override
  State<CounterUserQuotedCapsule> createState() =>
      _CounterUserQuotedCapsuleState();
}

class _CounterUserQuotedCapsuleState
    extends State<CounterUserQuotedCapsule> {
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _expanded = CounterDisclosureMemory.read(widget.disclosureKey);
  }

  @override
  void didUpdateWidget(covariant CounterUserQuotedCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.disclosureKey != widget.disclosureKey) {
      _expanded = CounterDisclosureMemory.read(widget.disclosureKey);
    }
  }

  void _setExpanded(bool value) {
    setState(() => _expanded = value);
    CounterDisclosureMemory.write(widget.disclosureKey, value);
  }

  Future<void> _handleTap() async {
    final onJump = widget.onJump;
    if (onJump == null) {
      _setExpanded(!_expanded);
      return;
    }
    final found = await onJump(widget.text, widget.userMessage);
    if (!found && mounted) _setExpanded(true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final snippet = widget.text
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[*_`]+'), '')
        .trim();
    return Container(
        decoration: BoxDecoration(
          color: colors.textPrimary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: colors.divider.withValues(alpha: 0.6),
            width: 0.8,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: widget.label,
                  child: InkWell(
                  key: const ValueKey('user-quoted-capsule-toggle'),
                  onTap: _handleTap,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.format_quote_rounded,
                            size: 15,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: widget.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      '  ${_expanded ? widget.text : snippet}',
                                ),
                              ],
                            ),
                            maxLines: _expanded ? null : 1,
                            overflow: _expanded
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: HermesType.support.copyWith(
                              color: colors.textPrimary.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: _expanded
                    ? Strings.of(context).chatFoldCollapse
                    : Strings.of(context).chatFoldExpand,
                child: InkWell(
                  key: const ValueKey('user-quoted-capsule-expand'),
                  onTap: () => _setExpanded(!_expanded),
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    child: Icon(
                      _expanded
                          ? HIcons.keyboard_arrow_up_rounded
                          : HIcons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: colors.textDisabled,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }
}
