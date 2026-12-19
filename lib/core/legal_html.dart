/// The web pages of the Terms and the Privacy Policy (web/terms.html, web/privacy.html), made
/// from the same text the app shows. Run `dart run tools/legal/make_pages.dart` after changing
/// lib/core/legal.dart; a test checks the pages are up to date.
library;

import 'legal.dart';

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// Plain text to HTML: the contact email becomes a mail link, "• " lines become a list.
String _body(String text) {
  String inline(String s) => _esc(s).replaceAll(contactEmail, '<a href="mailto:$contactEmail">$contactEmail</a>');
  final lines = text.split('\n');
  if (!lines.every((l) => l.startsWith('• '))) return '  <p>${inline(text)}</p>\n';
  return '  <ul>\n${[for (final l in lines) '    <li>${inline(l.substring(2))}</li>\n'].join()}  </ul>\n';
}

String legalPage({required bool isTerms}) {
  final title = isTerms ? 'Terms and Conditions' : 'Privacy Policy';
  final other = isTerms ? '<a href="privacy.html">Privacy Policy</a>' : '<a href="terms.html">Terms and Conditions</a>';
  final sections = isTerms ? terms : privacy;
  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>$title · Stormbound Isles</title>
  <style>
    body { margin: 0; background: #14110d; color: #e9dfcc; font: 16px/1.6 Georgia, 'Times New Roman', serif; }
    main { max-width: 720px; margin: 0 auto; padding: 32px 20px 64px; }
    h1 { color: #d7a85a; font-size: 30px; margin-bottom: 4px; }
    h2 { color: #d7a85a; font-size: 20px; margin-top: 32px; }
    a { color: #e6b968; }
    .date { color: #a89a80; margin-top: 0; }
    li { margin-bottom: 6px; }
  </style>
</head>
<body>
<main>
  <!-- Made by tools/legal/make_pages.dart from lib/core/legal.dart: edit that, not this. -->
  <h1>$title</h1>
  <p class="date">Stormbound Isles by $studio · last updated $legalDate</p>
${[for (final s in sections) '\n  <h2>${_esc(s.heading)}</h2>\n${_body(s.body)}'].join()}
  <p>$other · <a href="delete-account.html">Delete your account</a> · <a href="/">Play</a></p>
</main>
</body>
</html>
''';
}
