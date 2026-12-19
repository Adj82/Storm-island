/// The in-match settings: sound, the board, hints, effects and bot speed, plus the match's
/// own actions (rules, chronicle, shortcuts, leaving). Opened from the gear in the top bar.
library;

import 'package:flutter/material.dart';

import '../core/prefs.dart';
import 'board3d.dart' show board3dSupported;
import 'look.dart';

/// Opens [builder] as a panel sliding in from the right on a wide screen, or as a tall sheet
/// rising from the bottom on a phone.
Future<void> showSidePanel(BuildContext context, {required Widget Function(BuildContext, VoidCallback close) builder}) {
  final wide = MediaQuery.sizeOf(context).width >= 760;
  if (!wide) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: 0.82,
        child: Container(
          decoration: _panel(BorderRadius.vertical(top: Radius.circular(22))),
          child: SafeArea(top: false, child: builder(sheet, () => Navigator.pop(sheet))),
        ),
      ),
    );
  }
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialog, _, _) => Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 400,
            decoration: _panel(BorderRadius.circular(22)),
            child: builder(dialog, () => Navigator.pop(dialog)),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, a, _, child) {
      final k = Curves.easeOutCubic.transform(a.value);
      return Opacity(
        opacity: k,
        child: Transform.translate(offset: Offset(60 * (1 - k), 0), child: child),
      );
    },
  );
}

BoxDecoration _panel(BorderRadius radius) => BoxDecoration(
  gradient: const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF221B14), Color(0xFF120E0B)],
  ),
  borderRadius: radius,
  border: Border.all(color: Look.bronze.withValues(alpha: 0.45)),
  boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 40, offset: Offset(0, 12))],
);

/// What the settings panel can do besides flipping settings.
class MatchActions {
  const MatchActions({
    required this.rules,
    required this.chronicle,
    required this.leave,
    this.endMatch,
    this.shortcuts,
    this.hasBots = false,
  });
  final VoidCallback rules, chronicle, leave;

  /// Ends the match for everyone; null when this player may not.
  final VoidCallback? endMatch;

  /// Shows the keyboard shortcuts; null on a touch screen.
  final VoidCallback? shortcuts;

  /// Local bots sit at the table, so their speed can be set.
  final bool hasBots;
}

class MatchSettings extends StatelessWidget {
  const MatchSettings({super.key, required this.actions, required this.close});
  final MatchActions actions;
  final VoidCallback close;

  @override
  Widget build(BuildContext context) {
    void then(VoidCallback f) {
      close();
      f();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 8, 6),
          child: Row(
            children: [
              const Icon(Icons.settings_rounded, color: Look.bronze, size: 24),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Settings',
                  style: TextStyle(
                    fontFamily: 'Cinzel',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Look.parchment,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: close,
                icon: const Icon(Icons.close_rounded, color: Colors.white60),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Look.bronzeDark),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
            children: [
              const _Heading('Sound'),
              _Toggle(
                key: const Key('setMusic'),
                pref: Prefs.music,
                icon: Icons.music_note_rounded,
                title: 'Music',
                sub: 'The island\'s theme under the match',
              ),
              _Toggle(
                key: const Key('setSound'),
                pref: Prefs.sound,
                icon: Icons.volume_up_rounded,
                title: 'Sound effects',
                sub: 'Dice, cards, building and storms',
              ),
              const _Heading('Table'),
              if (board3dSupported)
                _Toggle(
                  key: const Key('setBoard3d'),
                  pref: Prefs.board3d,
                  icon: Icons.view_in_ar_rounded,
                  title: '3D board',
                  sub: 'Off shows the flat painted board',
                ),
              // only while the 3D board is on: the flat board is light already
              if (board3dSupported)
                ValueListenableBuilder<bool>(
                  valueListenable: Prefs.board3d,
                  builder: (context, on, _) => !on
                      ? const SizedBox.shrink()
                      : _Toggle(
                          key: const Key('setBatterySaver'),
                          pref: Prefs.batterySaver,
                          icon: Icons.battery_saver_rounded,
                          title: 'Battery saver',
                          sub: 'A lighter 3D board: cooler and quieter, a little less sharp',
                        ),
                ),
              _Toggle(
                key: const Key('setHints'),
                pref: Prefs.hints,
                icon: Icons.lightbulb_outline_rounded,
                title: 'Hints',
                sub: 'A line over the island that says what to do next',
              ),
              _Toggle(
                key: const Key('setCalm'),
                pref: Prefs.calm,
                icon: Icons.spa_outlined,
                title: 'Calm table',
                sub: 'No flying cards or big announcements',
              ),
              const _Heading('Numbers on the island'),
              const _NumbersShown(),
              if (actions.hasBots) ...[const _Heading('Bots'), const _BotSpeed()],
              const _Heading('Match'),
              _Action(icon: Icons.menu_book_rounded, title: 'Rulebook', onTap: () => then(actions.rules)),
              _Action(icon: Icons.history_edu_rounded, title: 'The Chronicle', onTap: () => then(actions.chronicle)),
              if (actions.shortcuts != null)
                _Action(
                  icon: Icons.keyboard_rounded,
                  title: 'Keyboard shortcuts',
                  onTap: () => then(actions.shortcuts!),
                ),
              _Action(icon: Icons.logout_rounded, title: 'Leave the match', onTap: () => then(actions.leave)),
              if (actions.endMatch != null)
                _Action(
                  key: const Key('endMatch'),
                  icon: Icons.stop_circle_outlined,
                  title: 'End the match',
                  danger: true,
                  onTap: () => then(actions.endMatch!),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
    child: Text(text.toUpperCase(), style: Look.label.copyWith(fontSize: 11.5)),
  );
}

/// A setting as a row: its seal, its name and what it does, and a bronze switch.
class _Toggle extends StatelessWidget {
  const _Toggle({super.key, required this.pref, required this.icon, required this.title, required this.sub});
  final ValueNotifier<bool> pref;
  final IconData icon;
  final String title, sub;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: pref,
    builder: (context, on, _) => _Row(
      icon: icon,
      lit: on,
      title: title,
      sub: sub,
      onTap: () => pref.value = !on,
      trailing: Switch(
        value: on,
        onChanged: (v) => pref.value = v,
        activeThumbColor: const Color(0xFF2A1A08),
        activeTrackColor: Look.bronze,
        inactiveThumbColor: Colors.white38,
        inactiveTrackColor: Colors.white10,
        trackOutlineColor: WidgetStatePropertyAll(Look.bronze.withValues(alpha: 0.4)),
      ),
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action({super.key, required this.icon, required this.title, required this.onTap, this.danger = false});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => _Row(
    icon: icon,
    lit: true,
    title: title,
    danger: danger,
    onTap: onTap,
    trailing: Icon(Icons.chevron_right_rounded, color: danger ? const Color(0xFFE0806A) : Colors.white38),
  );
}

class _Row extends StatefulWidget {
  const _Row({
    required this.icon,
    required this.lit,
    required this.title,
    required this.onTap,
    required this.trailing,
    this.sub,
    this.danger = false,
  });
  final IconData icon;
  final bool lit, danger;
  final String title;
  final String? sub;
  final VoidCallback onTap;
  final Widget trailing;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final tint = widget.danger ? const Color(0xFFE0806A) : Look.bronze;
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: hover ? 0.07 : 0.03),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tint.withValues(alpha: hover ? 0.5 : 0.14)),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.3, -0.4),
                    colors: widget.lit
                        ? widget.danger
                              ? const [Color(0xFFF2A08A), Color(0xFFB0503A), Color(0xFF5E2216)]
                              : const [Color(0xFFF2D28A), Color(0xFFB0813A), Color(0xFF6E4A1C)]
                        : const [Color(0xFF5A5048), Color(0xFF3A332C), Color(0xFF26211C)],
                  ),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 2))],
                ),
                child: Icon(widget.icon, size: 19, color: widget.lit ? const Color(0xFF2A1A08) : Colors.white38),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        fontFamily: 'Cinzel',
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: widget.danger ? const Color(0xFFF2B09A) : Look.parchment,
                      ),
                    ),
                    if (widget.sub != null)
                      Text(widget.sub!, style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ],
                ),
              ),
              widget.trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// Relaxed, Normal or Quick: how long bots wait between their moves.
class _BotSpeed extends StatelessWidget {
  const _BotSpeed();

  @override
  Widget build(BuildContext context) => _Choices(
    pref: Prefs.botSpeed,
    name: 'botSpeed',
    options: [
      ('relaxed', 'Relaxed', Icons.self_improvement_rounded),
      ('normal', 'Normal', Icons.directions_walk_rounded),
      ('quick', 'Quick', Icons.bolt_rounded),
    ],
  );
}

/// When the numbers on the island show, on either board.
class _NumbersShown extends StatelessWidget {
  const _NumbersShown();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Choices(
        pref: Prefs.numbers,
        name: 'numbers',
        options: [
          ('auto', 'Auto', Icons.ads_click_rounded),
          ('always', 'Always', Icons.visibility_rounded),
          ('off', 'Off', Icons.visibility_off_rounded),
        ],
      ),
      ValueListenableBuilder<String>(
        valueListenable: Prefs.numbers,
        builder: (context, mode, _) => Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Text(switch (mode) {
            'always' => 'Always on the tiles',
            'off' => 'Hidden; a rolled number still pops up',
            _ => 'While you point at the island, and when they are rolled',
          }, style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ),
      ),
    ],
  );
}

/// One setting with a few named choices, as a row of tiles: the chosen one gilded.
class _Choices extends StatelessWidget {
  const _Choices({required this.pref, required this.name, required this.options});

  final ValueNotifier<String> pref;

  /// Names the tiles' keys: `name-id`.
  final String name;
  final List<(String, String, IconData)> options;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: pref,
    builder: (context, chosen, _) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          for (final (id, label, icon) in options)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: InkWell(
                  key: Key('$name-$id'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => pref.value = id,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      gradient: chosen == id
                          ? const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFFE2B76A), Color(0xFF8C652B)],
                            )
                          : null,
                      color: chosen == id ? null : Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Look.bronze.withValues(alpha: chosen == id ? 0.9 : 0.2)),
                      boxShadow: [
                        if (chosen == id) BoxShadow(color: Look.bronze.withValues(alpha: 0.35), blurRadius: 12),
                      ],
                    ),
                    child: Column(
                      children: [
                        Icon(icon, size: 20, color: chosen == id ? const Color(0xFF2A1A08) : Colors.white60),
                        const SizedBox(height: 3),
                        Text(
                          label,
                          style: TextStyle(
                            fontFamily: 'Cinzel',
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: chosen == id ? const Color(0xFF2A1A08) : Colors.white70,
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
    ),
  );
}

/// The keys a match answers to, for the shortcuts card.
const matchShortcuts = [
  ('Space or R', 'Roll the dice'),
  ('1  2  3', 'Passage, Inn, Guildhall'),
  ('X', 'Send an Expedition'),
  ('T', 'Open the market'),
  ('E or Enter', 'End your turn'),
  ('Esc', 'Put the chosen build away'),
  ('C', 'The Chronicle'),
  ('S', 'Settings'),
  ('?', 'This list'),
];

class ShortcutsCard extends StatelessWidget {
  const ShortcutsCard({super.key});

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
      decoration: _panel(BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('KEYBOARD', style: Look.label),
          const SizedBox(height: 12),
          for (final (keys, what) in matchShortcuts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 120,
                    child: Wrap(
                      spacing: 4,
                      children: [
                        for (final k in keys.split(' or '))
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Look.bronze.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              k,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Look.parchment),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Text(what, style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ),
        ],
      ),
    ),
  );
}
