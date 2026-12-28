import 'package:flutter/widgets.dart';

/// Longest selection "Ask about this" quotes before cutting with an ellipsis.
const int askAboutQuoteMaxChars = 2000;

/// Markdown quote of a transcript selection: trimmed, capped at [maxChars]
/// (with `…`) and with `> ` before every line. Blank selections yield ''.
String buildAskAboutQuote(
  String selected, {
  int maxChars = askAboutQuoteMaxChars,
}) {
  var text = selected.replaceAll('\r\n', '\n').trim();
  if (text.isEmpty) return '';
  if (text.length > maxChars) {
    text = '${text.substring(0, maxChars).trimRight()}…';
  }
  return text
      .split('\n')
      .map((line) {
        final trimmed = line.trimRight().trimLeft();
        return trimmed.isEmpty ? '>' : '> $trimmed';
      })
      .join('\n');
}

/// Puts [quote] into the composer without sending: an empty composer gets the
/// quote alone, otherwise it follows the existing text after a blank line.
/// Either way a blank line follows it and the cursor lands after it.
TextEditingValue insertQuoteIntoComposer(
  TextEditingValue current,
  String quote,
) {
  if (quote.isEmpty) return current;
  final existing = current.text.trimRight();
  final text = existing.isEmpty ? '$quote\n\n' : '$existing\n\n$quote\n\n';
  return TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}


/// Un fragmento que el usuario citó para preguntar. Vive en el composer como
/// chip y solo se convierte en bloque Markdown al enviar.
class ComposerQuote {
  /// Texto ya recortado y con el tope de [askAboutQuoteMaxChars], sin `>`.
  final String text;
  final Object? sourceIdentity;
  final String? sourceLabel;

  const ComposerQuote({
    required this.text,
    this.sourceIdentity,
    this.sourceLabel,
  });

  Map<String, dynamic> toJson() => {
    'text': text,
    if (sourceLabel != null) 'sourceLabel': sourceLabel,
  };

  static ComposerQuote? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = raw['text'];
    if (text is! String || text.trim().isEmpty) return null;
    final label = raw['sourceLabel'];
    return ComposerQuote(
      text: text,
      sourceLabel: label is String ? label : null,
    );
  }

  String get markdown => buildAskAboutQuote(text);
}

/// Antepone los bloques citados al texto escrito, como hacen el escritorio y
/// la inserción antigua: las citas van primero y el texto del usuario después.
String composeQuotedText(List<ComposerQuote> quotes, String typed) {
  final body = typed.trim();
  final blocks = quotes
      .map((quote) => quote.markdown)
      .where((block) => block.isNotEmpty)
      .toList(growable: false);
  if (blocks.isEmpty) return body;
  final quoted = blocks.join('\n\n');
  return body.isEmpty ? quoted : '$quoted\n\n$body';
}


/// Separa las citas iniciales (`> …`) del texto que escribió el usuario.
///
/// El transporte sigue enviando el Markdown original; esto es solo para pintar
/// en la burbuja la cita como cápsula y dejar el hecho de que la pregunta no
/// se pliegue junto con el texto citado.
class ParsedUserQuotes {
  final List<String> quotes;
  final String body;

  const ParsedUserQuotes({required this.quotes, required this.body});
}

ParsedUserQuotes splitLeadingUserQuotes(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');
  final quotes = <String>[];
  var i = 0;
  while (i < lines.length && lines[i].startsWith('>')) {
    final block = <String>[];
    while (i < lines.length && lines[i].startsWith('>')) {
      final line = lines[i];
      block.add(line.startsWith('> ') ? line.substring(2) : line.substring(1));
      i++;
    }
    final quote = block.join('\n').trim();
    if (quote.isNotEmpty) quotes.add(quote);
    var next = i;
    while (next < lines.length && lines[next].trim().isEmpty) {
      next++;
    }
    if (next < lines.length && lines[next].startsWith('>')) {
      i = next;
      continue;
    }
    i = next;
    break;
  }
  if (quotes.isEmpty) {
    return ParsedUserQuotes(quotes: const [], body: normalized);
  }
  return ParsedUserQuotes(
    quotes: List.unmodifiable(quotes),
    body: lines.sublist(i).join('\n').trim(),
  );
}
