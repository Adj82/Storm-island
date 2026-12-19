/// The Terms and Conditions and the Privacy Policy, read inside the game (the text is in
/// lib/core/legal.dart), and the line that credits the people who make the game.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../account/account.dart';
import '../account/accounts.dart';
import '../core/legal.dart';
import 'crest.dart';
import 'fx.dart';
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

/// "I am 18 or older and agree to the Terms and Conditions and the Privacy Policy", with both readable.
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
                child: Text('I am 18 or older and agree to the ', style: text),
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

/// Shown before playing to a signed-in player who has not agreed to the current Terms and
/// Privacy Policy (an older account, or after the documents changed).
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key, required this.accounts});
  final Accounts accounts;

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool agreed = false;
  bool busy = false;
  String? problem;

  Future<void> _continue() async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await widget.accounts.agreeToTerms();
    } on Object catch (e) {
      if (mounted) setState(() => problem = e is AccountError ? e.message : 'Could not save that: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final soft = TextStyle(color: Look.parchment.withValues(alpha: 0.7), height: 1.45);
    return Scaffold(
      key: const Key('consentScreen'),
      backgroundColor: Look.deepSea,
      body: Stack(
        children: [
          const Positioned.fill(child: StormBackdrop()),
          const Positioned.fill(child: ColoredBox(color: Color(0x8804070A))),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: StormCrest(size: 96)),
                      const SizedBox(height: 16),
                      const Text(
                        'Before you play',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: Look.parchment,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Please read and agree to our Terms and Conditions and Privacy Policy '
                        '(updated $legalDate). They say what we keep about you, why, and how to '
                        'see or delete it.',
                        textAlign: TextAlign.center,
                        style: soft,
                      ),
                      const SizedBox(height: 18),
                      AgreeToTerms(agreed: agreed, onChanged: (v) => setState(() => agreed = v)),
                      const SizedBox(height: 16),
                      Center(
                        child: ForgeButton(
                          key: const Key('consentContinue'),
                          label: busy ? 'Saving…' : 'Continue',
                          icon: Icons.check_rounded,
                          big: true,
                          onTap: busy || !agreed ? null : _continue,
                        ),
                      ),
                      if (problem != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          problem!,
                          textAlign: TextAlign.center,
                          style: soft.copyWith(color: Look.ember),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Center(
                        child: TextButton.icon(
                          onPressed: busy ? null : widget.accounts.signOut,
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('Sign out instead'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Your data": everything the game keeps about the player, readable and copyable.
Future<void> showMyData(BuildContext context, Accounts accounts) {
  final text = const JsonEncoder.withIndent('  ').convert(accounts.myData());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Look.panel,
    showDragHandle: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.9,
      child: ListView(
        key: const Key('myDataSheet'),
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 32),
        children: [
          const Text(
            'Your data',
            style: TextStyle(fontFamily: 'Cinzel', fontSize: 24, fontWeight: FontWeight.w700, color: Look.parchment),
          ),
          const SizedBox(height: 6),
          Text(
            'Everything Stormbound Isles keeps about your account. Rooms of online matches also '
            'show the name you had at each table. To correct something, change it in Settings; '
            'to erase it all, delete your account. Questions: $contactEmail.',
            style: TextStyle(color: Look.parchment.withValues(alpha: 0.7), height: 1.45),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Copied')));
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy all'),
            ),
          ),
          const SizedBox(height: 8),
          SelectableText(
            text,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12.5,
              height: 1.4,
              color: Look.parchment.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    ),
  );
}
