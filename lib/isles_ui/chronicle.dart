/// The chronicle: everything that happened in a match, as an illuminated record grouped by
/// round, plus the short live feed of the latest events shown beside the island.
library;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'look.dart';

/// What kind of moment a chronicle line records: it picks the line's seal and colour.
enum ChronicleKind {
  start(Icons.sailing_rounded, Color(0xFF9FB7C4)),
  roll(Icons.casino_rounded, Color(0xFFEDE3CB)),
  harvest(Icons.agriculture_rounded, Color(0xFF9CCC65)),
  build(Icons.construction_rounded, Color(0xFFC8963E)),
  trade(Icons.handshake_rounded, Color(0xFF4FC3F7)),
  lore(Icons.auto_stories_rounded, Color(0xFFB39DDB)),
  totem(Icons.token_rounded, Color(0xFFFF7A3C)),
  warning(Icons.warning_amber_rounded, Color(0xFFFFB74D)),
  disaster(Icons.storm_rounded, Color(0xFFFF5A3C)),
  award(Icons.military_tech_rounded, Color(0xFFF2C14E)),
  discard(Icons.delete_sweep_rounded, Color(0xFFE0806A)),
  finale(Icons.emoji_events_rounded, Color(0xFFF2C14E));

  const ChronicleKind(this.icon, this.colour);
  final IconData icon;
  final Color colour;

  /// Reads what kind of line [line] is from the words the engine writes.
  static ChronicleKind of(String line) {
    final l = line.toLowerCase();
    bool has(String w) => l.contains(w);
    if (has(' wins with') || has('final round') || has('reaches ') || has('the game goes on')) return finale;
    if (l.startsWith('warning')) return warning;
    if (has('the reckoning') || has('flood strikes') || has('volcano erupts')) return disaster;
    if (has('island rises') || has('settlers are ashore') || has(' places ')) return start;
    if (has(' discards ') || has('must discard')) return discard;
    if (has(' takes the ') || has(' loses the ')) return award;
    if (has('storm harvest gathers') || has('storm harvest finds')) return harvest;
    if (has(' plays ') || has('lore card') || has('tide turner holds')) return lore;
    if (has('totem') || has('takes a resource')) return totem;
    if (has(' rolls ')) return roll;
    if (has(' gets ') || has('starts with') || has('expedition')) return harvest;
    if (has(' builds ') || has(' raises ')) return build;
    if (has(' offers ') || has(' accepts') || has(' declines ') || has(' counters') || has(' trades ')) return trade;
    return start;
  }
}

/// [line] as rich text: player names in their colours and bold, resource amounts with their
/// pictures, the dice total stamped out.
InlineSpan chronicleSpan(String line, Game g, TextStyle base, {double icon = 18}) {
  final names = <String, int>{
    for (var i = 0; i < g.playerCount; i++)
      if (g.players[i].name.trim().isNotEmpty) g.players[i].name: i,
  };
  final res = Resource.values.map((r) => r.label).join('|');
  final who = names.keys.map(RegExp.escape).toList()..sort((a, b) => b.length.compareTo(a.length));
  final pattern = RegExp(
    [
      if (who.isNotEmpty) '(?<who>${who.join('|')})',
      r'(?<res>\d+) (?<kind>' + res + r')\b',
      r'(?<roll>rolls \d+)',
    ].join('|'),
  );
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in pattern.allMatches(line)) {
    if (m.start > at) spans.add(TextSpan(text: line.substring(at, m.start)));
    at = m.end;
    final name = m.namedGroup('who');
    final count = m.namedGroup('res');
    final roll = m.namedGroup('roll');
    if (name != null) {
      final p = names[name]!;
      spans.add(
        TextSpan(
          text: name,
          style: TextStyle(color: Color.lerp(Look.player(p), Colors.white, 0.25), fontWeight: FontWeight.w700),
        ),
      );
    } else if (count != null) {
      final r = Resource.values.firstWhere((r) => r.label == m.namedGroup('kind'));
      spans
        ..add(
          TextSpan(
            text: '$count ',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        )
        ..add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Tooltip(
                message: r.label,
                child: ResourceIcon(r, size: icon),
              ),
            ),
          ),
        );
    } else if (roll != null) {
      spans.add(
        TextSpan(
          text: roll,
          style: const TextStyle(fontWeight: FontWeight.w800, color: Look.parchment),
        ),
      );
    }
  }
  if (at < line.length) spans.add(TextSpan(text: line.substring(at)));
  return TextSpan(style: base, children: spans);
}

/// A small round seal with the kind's sign, in its colour.
class ChronicleSeal extends StatelessWidget {
  const ChronicleSeal(this.kind, {super.key, this.size = 26, this.lit = true});
  final ChronicleKind kind;
  final double size;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final c = kind.colour;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [Color.lerp(c, Colors.black, lit ? 0.45 : 0.7)!, Color.lerp(c, Colors.black, lit ? 0.78 : 0.88)!],
        ),
        border: Border.all(color: c.withValues(alpha: lit ? 0.85 : 0.35), width: 1.2),
        boxShadow: [if (lit) BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: size * 0.4)],
      ),
      child: Icon(kind.icon, size: size * 0.56, color: lit ? c : c.withValues(alpha: 0.55)),
    );
  }
}

/// The whole chronicle: the newest round first, each round under an engraved heading,
/// with a row of seals to follow one player.
class ChroniclePanel extends StatefulWidget {
  const ChroniclePanel(this.g, {super.key, this.onClose});
  final Game g;
  final VoidCallback? onClose;

  @override
  State<ChroniclePanel> createState() => _ChroniclePanelState();
}

class _ChroniclePanelState extends State<ChroniclePanel> {
  /// Only lines naming this player, when one is picked.
  int? _only;

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final rounds = <int, List<int>>{};
    for (var i = g.log.length - 1; i >= 0; i--) {
      if (_only != null && !g.log[i].contains(g.players[_only!].name)) continue;
      final r = i < g.logRounds.length ? g.logRounds[i] : g.round;
      (rounds[r] ??= []).add(i);
    }
    final newest = g.log.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 8, 4),
          child: Row(
            children: [
              const Icon(Icons.history_edu_rounded, color: Look.bronze, size: 26),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'The Chronicle',
                  style: TextStyle(
                    fontFamily: 'Cinzel',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Look.parchment,
                  ),
                ),
              ),
              if (widget.onClose != null)
                IconButton(
                  tooltip: 'Close',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, color: Colors.white60),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _FilterChip(
                label: 'Everyone',
                colour: Look.bronze,
                on: _only == null,
                onTap: () => setState(() => _only = null),
              ),
              for (var p = 0; p < g.playerCount; p++)
                _FilterChip(
                  label: g.players[p].name,
                  colour: Look.player(p),
                  on: _only == p,
                  onTap: () => setState(() => _only = _only == p ? null : p),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: Look.bronzeDark),
        Expanded(
          child: rounds.isEmpty
              ? const Center(
                  child: Text('Nothing yet.', style: TextStyle(color: Colors.white38)),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                  children: [
                    for (final MapEntry(key: round, value: lines) in rounds.entries) ...[
                      _RoundHeading(round),
                      for (final i in lines) _Line(g, g.log[i], fresh: i == newest),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.colour, required this.on, required this.onTap});
  final String label;
  final Color colour;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: on ? colour.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: on ? colour : Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, color: on ? Look.parchment : Colors.white60)),
        ],
      ),
    ),
  );
}

class _RoundHeading extends StatelessWidget {
  const _RoundHeading(this.round);
  final int round;

  @override
  Widget build(BuildContext context) {
    final line = Expanded(
      child: Container(
        height: 1,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Colors.transparent, Look.bronzeDark, Colors.transparent]),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(round == 0 ? 'SETTLING' : 'ROUND $round', style: Look.label.copyWith(fontSize: 12)),
          ),
          line,
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.g, this.text, {this.fresh = false});
  final Game g;
  final String text;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final kind = ChronicleKind.of(text);
    final big = kind == ChronicleKind.disaster || kind == ChronicleKind.finale || kind == ChronicleKind.warning;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
      decoration: BoxDecoration(
        color: big
            ? kind.colour.withValues(alpha: 0.1)
            : fresh
            ? Colors.white.withValues(alpha: 0.05)
            : null,
        borderRadius: BorderRadius.circular(10),
        border: big ? Border.all(color: kind.colour.withValues(alpha: 0.35)) : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChronicleSeal(kind, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text.rich(
                chronicleSpan(
                  text,
                  g,
                  TextStyle(fontSize: 13.5, height: 1.35, color: fresh || big ? Colors.white : Colors.white70),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The latest few lines of the chronicle, newest at the bottom and brightest, fading upward.
/// Sits beside the island on a wide screen; a tap opens the whole chronicle.
class ChronicleFeed extends StatelessWidget {
  const ChronicleFeed(this.g, {super.key, this.count = 4, this.onOpen});
  final Game g;
  final int count;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final start = (g.log.length - count).clamp(0, g.log.length);
    final lines = [for (var i = start; i < g.log.length; i++) i];
    return MouseRegion(
      cursor: onOpen == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 12, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Colors.black.withValues(alpha: 0.62), Colors.black.withValues(alpha: 0.18)],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border(left: BorderSide(color: Look.bronze.withValues(alpha: 0.6), width: 2)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('CHRONICLE', style: Look.label.copyWith(fontSize: 10.5, letterSpacing: 2.4)),
                  const Spacer(),
                  if (onOpen != null) const Icon(Icons.open_in_full_rounded, size: 13, color: Colors.white38),
                ],
              ),
              const SizedBox(height: 4),
              for (final (k, i) in lines.indexed)
                AnimatedOpacity(
                  key: ValueKey('feed-$i'),
                  duration: const Duration(milliseconds: 300),
                  opacity: 0.4 + 0.6 * (k + 1) / lines.length,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ChronicleSeal(ChronicleKind.of(g.log[i]), size: 20, lit: k == lines.length - 1),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 1.5),
                            child: Text.rich(
                              chronicleSpan(
                                g.log[i],
                                g,
                                TextStyle(
                                  fontSize: 12.5,
                                  height: 1.3,
                                  color: k == lines.length - 1 ? Colors.white : Colors.white70,
                                ),
                                icon: 16,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
