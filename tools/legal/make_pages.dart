// Writes web/terms.html and web/privacy.html from lib/core/legal.dart.
// Run from the repo root: dart run tools/legal/make_pages.dart
import 'dart:io';

import 'package:stormbound_client/core/legal_html.dart';

void main() {
  File('web/terms.html').writeAsStringSync(legalPage(isTerms: true));
  File('web/privacy.html').writeAsStringSync(legalPage(isTerms: false));
  stdout.writeln('Wrote web/terms.html and web/privacy.html');
}
