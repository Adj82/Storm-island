/// The Terms and Conditions and the Privacy Policy, read inside the game (the text is in
/// lib/core/legal.dart), and the line that credits the people who make the game.
library;

import 'package:flutter/material.dart';

import '../core/legal.dart';
import 'look.dart';

enum LegalPage { terms, privacy }

/// Opens the Terms ([LegalPage.terms]) or the Privacy Policy over the current screen.
Future<void> showLegal(BuildContext context, LegalPage page) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Look.panel,
  showDragHandle: true,
  builder: (context) => _LegalSheet(page),
);

class _LegalSheet extends StatelessWidget {
  const _LegalSheet(this.page);
  final LegalPage page;

  @override
  Widget build(BuildContext context) {
    final isTerms = page == LegalPage.terms;
    final sections = isTerms ? terms : privacy;
    final soft = TextStyle(color: Look.parchment.withValues(alpha: 0.78), height: 1.5, fontSize: 14.5);
    return FractionallySizedBox(
      heightFactor: 0.9,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            key: Key(isTerms ? 'termsSheet' : 'privacySheet'),
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 32),
            children: [
              Text(
                isTerms ? 'Terms and Conditions' : 'Privacy Policy',
                style: const TextStyle(
                  fontFamily: 'Cinzel',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: Look.parchment,
                ),
              ),
              const SizedBox(height: 4),
              Text('Stormbound Isles by $studio · $legalDate', style: soft.copyWith(fontSize: 13)),
              for (final s in sections) ...[
                const SizedBox(height: 18),
                Text(s.heading, style: Look.label.copyWith(letterSpacing: 1.2, fontSize: 14)),
                const SizedBox(height: 6),
                Text(s.body, style: soft),
              ],
              const SizedBox(height: 22),
              Text('Also on the web: ${isTerms ? termsUrl : privacyUrl}', style: soft.copyWith(fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "I agree to the Terms and Conditions and the Privacy Policy", with both readable.
class AgreeToTerms extends StatelessWidget {
  const AgreeToTerms({super.key, required this.agreed, required this.onChanged});
  final bool agreed;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = TextStyle(color: Look.parchment.withValues(alpha: 0.8), fontSize: 14.5, height: 1.4);
    Widget link(String label, LegalPage page) => InkWell(
      key: Key(page == LegalPage.terms ? 'readTerms' : 'readPrivacy'),
      onTap: () => showLegal(context, page),
      child: Text(
        label,
        style: text.copyWith(
          color: Look.bronze,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationColor: Look.bronze,
        ),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Checkbox(
          key: const Key('agreeTerms'),
          value: agreed,
          onChanged: (v) => onChanged(v ?? false),
          activeColor: Look.bronze,
          checkColor: Look.deepSea,
          side: BorderSide(color: Look.bronze.withValues(alpha: 0.8), width: 1.6),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GestureDetector(
                onTap: () => onChanged(!agreed),
                child: Text('I agree to the ', style: text),
              ),
              link('Terms and Conditions', LegalPage.terms),
              Text(' and the ', style: text),
              link('Privacy Policy', LegalPage.privacy),
            ],
          ),
        ),
      ],
    );
  }
}

/// "A game by Imaginati", for the bottom of the sign-in screen.
String get madeBy => 'A game by $studio';

/// "Adhiraj and Dhruv".
String get foundersLine => founders.length < 2
    ? founders.join()
    : '${founders.sublist(0, founders.length - 1).join(', ')} and ${founders.last}';
