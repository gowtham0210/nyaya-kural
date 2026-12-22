import 'package:material_ui/material_ui.dart';

/// Turns `plain **bold** plain` into text spans. An unmatched `**` is shown as written, never swallowed.
List<InlineSpan> faqSpans(String text, {required TextStyle base, required TextStyle bold}) {
  final parts = text.split('**');
  if (parts.length.isEven) return [TextSpan(text: text, style: base)]; // unbalanced markers: show the text untouched
  return [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty) TextSpan(text: parts[i], style: i.isOdd ? bold : base),
  ];
}

/// The answer without its bold markers (for tests and screen readers).
String faqPlain(String text) => text.split('**').length.isEven ? text : text.replaceAll('**', '');
