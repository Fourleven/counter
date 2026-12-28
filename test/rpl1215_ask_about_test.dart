import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/chat_ask_about.dart';

void main() {
  group('ask about this quote', () {
    test('quotes every line with "> " and trims the selection', () {
      expect(
        buildAskAboutQuote('  \n first line \nsecond line\n\n third  \n '),
        '> first line\n> second line\n>\n> third',
      );
    });

    test('a blank selection yields no quote', () {
      expect(buildAskAboutQuote('  \n\t '), isEmpty);
    });

    test('caps long selections with an ellipsis', () {
      final quote = buildAskAboutQuote('a' * 5000);
      expect(quote, '> ${'a' * askAboutQuoteMaxChars}…');
      final short = buildAskAboutQuote('abcdef', maxChars: 3);
      expect(short, '> abc…');
    });

    test('an empty composer gets the quote, a blank line and the cursor', () {
      final value = insertQuoteIntoComposer(TextEditingValue.empty, '> hi');
      expect(value.text, '> hi\n\n');
      expect(value.selection, const TextSelection.collapsed(offset: 6));
    });

    test('existing composer text is kept and the quote follows it', () {
      final value = insertQuoteIntoComposer(
        const TextEditingValue(
          text: 'my draft  \n',
          selection: TextSelection.collapsed(offset: 2),
        ),
        '> hi',
      );
      expect(value.text, 'my draft\n\n> hi\n\n');
      expect(
        value.selection,
        TextSelection.collapsed(offset: value.text.length),
      );
    });
  });

  group('ComposerQuote y composeQuotedText', () {
    test('varias citas van antes del texto, separadas por línea en blanco', () {
      const quotes = [
        ComposerQuote(text: 'primera', sourceLabel: '望'),
        ComposerQuote(text: 'segunda\nlínea', sourceLabel: '望'),
      ];
      expect(
        composeQuotedText(quotes, 'mi pregunta'),
        '> primera\n\n> segunda\n> línea\n\nmi pregunta',
      );
      expect(composeQuotedText(const [], 'solo texto'), 'solo texto');
      expect(composeQuotedText(quotes, '  '), '> primera\n\n> segunda\n> línea');
    });
  });

  group('splitLeadingUserQuotes', () {
    test('separa una cita inicial y deja intacta la pregunta', () {
      final parsed = splitLeadingUserQuotes('> cita uno\n> cita dos\n\nmi pregunta');
      expect(parsed.quotes, ['cita uno\ncita dos']);
      expect(parsed.body, 'mi pregunta');
    });

    test('separa varias citas y no toca texto sin cita', () {
      final parsed = splitLeadingUserQuotes('> a\n\n> b\n\npregunta');
      expect(parsed.quotes, ['a', 'b']);
      expect(parsed.body, 'pregunta');
      final plain = splitLeadingUserQuotes('solo pregunta');
      expect(plain.quotes, isEmpty);
      expect(plain.body, 'solo pregunta');
    });
  });

  group('ComposerQuote serialización de borrador', () {
    test('guarda texto y etiqueta, y restaura sin identidad', () {
      const quote = ComposerQuote(text: 'hola\nlinea', sourceLabel: '望');
      final restored = ComposerQuote.fromJson(quote.toJson())!;
      expect(restored.text, 'hola\nlinea');
      expect(restored.sourceLabel, '望');
      expect(ComposerQuote.fromJson({'text': '  '}), isNull);
    });
  });
}
