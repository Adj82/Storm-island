import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/core/legal.dart';
import 'package:stormbound_client/core/legal_html.dart';

void main() {
  test('the web pages say what the app says (dart run tools/legal/make_pages.dart)', () {
    expect(File('web/terms.html').readAsStringSync(), legalPage(isTerms: true));
    expect(File('web/privacy.html').readAsStringSync(), legalPage(isTerms: false));
  });

  test('both pages name the studio and the contact email', () {
    for (final page in [legalPage(isTerms: true), legalPage(isTerms: false)]) {
      expect(page, contains(studio));
      expect(page, contains('mailto:$contactEmail'));
      expect(page, isNot(contains('Google Play page')));
    }
  });
}
