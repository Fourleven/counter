import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../theme/hermes_tokens.dart';
import '../../utils/chat_ask_about.dart';

/// Citas sobre el composer: filas planas dentro de la misma superficie, sin
/// una segunda tarjeta redondeada que flote sobre el borde. El marco redondeado
/// es solo el del composer.
class ComposerQuoteBar extends StatelessWidget {
  const ComposerQuoteBar({
    super.key,
    required this.quotes,
    required this.onOpen,
    required this.onRemove,
  });

  final List<ComposerQuote> quotes;
  final ValueChanged<int> onOpen;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    if (quotes.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).hermes;
    final strings = Strings.of(context);
    return Padding(
      key: const ValueKey('composer-quote-bar'),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var index = 0; index < quotes.length; index++) ...[
            if (index > 0)
              Divider(
                height: 1,
                thickness: 0.6,
                color: colors.divider.withValues(alpha: 0.5),
              ),
            _QuoteRow(
              key: ValueKey('composer-quote-$index'),
              quote: quotes[index],
              label: strings.chatQuoteChipLabel(
                quotes[index].sourceLabel ?? '',
              ),
              removeLabel: strings.chatQuoteRemove,
              colors: colors,
              onOpen: () => onOpen(index),
              onRemove: () => onRemove(index),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuoteRow extends StatelessWidget {
  const _QuoteRow({
    super.key,
    required this.quote,
    required this.label,
    required this.removeLabel,
    required this.colors,
    required this.onOpen,
    required this.onRemove,
  });

  final ComposerQuote quote;
  final String label;
  final String removeLabel;
  final HermesThemeColors colors;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final snippet = quote.text
        .replaceAll('\r', '')
        .replaceAll('\n', ' ')
        .replaceAll(RegExp(r'[*_`]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: label,
            excludeSemantics: true,
            child: InkWell(
              onTap: onOpen,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Icon(
                      Icons.format_quote_rounded,
                      size: 15,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            TextSpan(text: '  $snippet'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HermesType.support.copyWith(
                          color: colors.textSecondary,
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
          label: removeLabel,
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('composer-quote-remove'),
            onTap: onRemove,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                Icons.close_rounded,
                size: 17,
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Píldoras de cierre del asistente: rellenan el composer, nunca envían.
class AssistantSuggestionRail extends StatelessWidget {
  const AssistantSuggestionRail({
    super.key,
    required this.suggestions,
    required this.onTap,
  });

  final List<String> suggestions;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).hermes;
    return Padding(
      key: const ValueKey('assistant-suggestions-rail'),
      padding: const EdgeInsets.fromLTRB(12, 2, 16, 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var index = 0; index < suggestions.length; index++)
            Semantics(
              button: true,
              label: suggestions[index],
              excludeSemantics: true,
              child: OutlinedButton(
                key: ValueKey('assistant-suggestion-$index'),
                onPressed: () => onTap(suggestions[index]),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  side: BorderSide(
                    color: colors.divider.withValues(alpha: 0.8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: HermesType.support.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  suggestions[index],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Entrega la acción de rellenar una sugerencia a las respuestas del asistente
/// sin pasar el callback por cada capa de burbuja.
class AssistantSuggestionScope extends InheritedWidget {
  const AssistantSuggestionScope({
    super.key,
    required this.onTap,
    required super.child,
  });

  final ValueChanged<String>? onTap;

  static AssistantSuggestionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AssistantSuggestionScope>();

  @override
  bool updateShouldNotify(AssistantSuggestionScope oldWidget) =>
      oldWidget.onTap != onTap;
}
