/// The landing page: the island under its storm, today's island, and every way to play.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/prefs.dart';
import '../isles/isles.dart';
import 'board.dart';
import 'fx.dart';
import 'look.dart';
import 'online_play.dart';
import 'rules_sheet.dart';
import 'table.dart';
import 'table_screen.dart';

/// Opens a match straight from the address bar, for testing:
/// `?isles=hhbb&seed=5&auto=60` (h = human, b = bot; bots play `auto` moves for everyone first).
class IslesLaunch {
  const IslesLaunch(this.seats, this.seed, this.autoplay);

  static IslesLaunch? fromUri(Uri uri) {
    final q = uri.queryParameters;
    final code = q['isles'];
    if (code == null) return null;
    final seats = [for (final ch in code.split('')) ch == 'b' ? Seat.bot : Seat.human];
    if (seats.length < Rules.minPlayers || seats.length > Rules.maxPlayers) return null;
    return IslesLaunch(seats, int.tryParse(q['seed'] ?? '') ?? 1, int.tryParse(q['auto'] ?? '') ?? 0);
  }

  final List<Seat> seats;
  final int seed;
  final int autoplay;

  Widget screen() => TableScreen(
    config: GameConfig(seed: seed, names: _defaultNames(seats)),
    seats: seats,
    save: false,
    autoplay: autoplay,
  );
}

const _humanNames = ['Asha', 'Ben', 'Chitra', 'Dev'];
const _botNames = ['Bot Coral', 'Bot Gale', 'Bot Ember', 'Bot Reef'];

List<String> _defaultNames(List<Seat> seats) => [
  for (var i = 0; i < seats.length; i++) seats[i] == Seat.bot ? _botNames[i] : _humanNames[i],
];

/// Today's island: the same for everyone on the same day.
int _islandOfTheDay() {
  final d = DateTime.now();
  return d.year * 10000 + d.month * 100 + d.day;
}

class IslesHomeScreen extends StatefulWidget {
  const IslesHomeScreen({super.key});

  @override
  State<IslesHomeScreen> createState() => _IslesHomeScreenState();
}

class _IslesHomeScreenState extends State<IslesHomeScreen> with SingleTickerProviderStateMixin {
  late final AnimationController storm = AnimationController(vsync: this, duration: const Duration(seconds: 14))
    ..repeat();

  // Pass & play setup.
  int players = 4;
  final seats = [Seat.human, Seat.human, Seat.bot, Seat.bot];
  final names = [for (var i = 0; i < Rules.maxPlayers; i++) TextEditingController()];
  final seed = TextEditingController();

  final roomCode = TextEditingController();
  final daily = _islandOfTheDay();
  late final Game dailyIsland = Game(GameConfig(seed: daily, names: const ['a', 'b', 'c']));

  SavedTable? saved;
  Game? savedGame;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  void _loadSaved() {
    saved = SavedTable.tryParse(Prefs.islesMatch.value);
    final s = saved;
    savedGame = s == null ? null : Game.replay(s.config, s.actions);
  }

  @override
  void dispose() {
    storm.dispose();
    for (final n in names) {
      n.dispose();
    }
    seed.dispose();
    roomCode.dispose();
    super.dispose();
  }

  Future<void> _open(Widget screen) async {
    final result = await Navigator.of(context).push(
      PageRouteBuilder<Object?>(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => screen,
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
      ),
    );
    // An ended match: drop its save again, in case a bot moved while the page closed.
    if (result == TableScreen.ended) Prefs.islesMatch.value = '';
    if (mounted) setState(_loadSaved);
  }

  Future<void> _endSaved() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Look.panel,
        title: const Text('End this match?'),
        content: const Text('The saved match is thrown away and cannot be continued.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _blood, foregroundColor: Look.parchment),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End match'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Prefs.islesMatch.value = '';
    setState(_loadSaved);
  }

  String get _me => Prefs.nameOr('You');

  /// Solo matches are played on today's island.
  void _solo() {
    final chosen = [Seat.human, Seat.bot, Seat.bot, Seat.bot];
    final config = GameConfig(seed: daily, names: [_me, _botNames[1], _botNames[2], _botNames[3]]);
    _open(TableScreen(config: config, seats: chosen));
  }

  void _startPassAndPlay() {
    final chosen = seats.take(players).toList();
    final fallback = _defaultNames(chosen);
    final config = GameConfig(
      seed: int.tryParse(seed.text.trim()) ?? DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
      names: [for (var i = 0; i < players; i++) names[i].text.trim().isEmpty ? fallback[i] : names[i].text.trim()],
    );
    _open(TableScreen(config: config, seats: chosen));
  }

  void _online(OnlineGo go, [String? code]) => _open(OnlinePlayScreen(go: go, code: code));

  String get _typedCode => roomCode.text.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();

  void _joinRoom() {
    if (_typedCode.length != 6) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Room codes have 6 letters and numbers.')));
      return;
    }
    _online(OnlineGo.join, _typedCode);
  }

  Future<void> _editName() async {
    final c = TextEditingController(text: Prefs.name.value);
    final v = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Look.panel,
        title: const Text('Your captain name'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 20,
          onSubmitted: (t) => Navigator.pop(context, t),
          decoration: const InputDecoration(border: OutlineInputBorder(), prefixIcon: Icon(Icons.sailing)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (v != null && mounted) setState(() => Prefs.name.value = v.trim());
  }

  void _passAndPlaySheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) {
          void update(VoidCallback f) {
            setState(f);
            setSheet(() {});
          }

          final humans = seats.take(players).where((s) => s == Seat.human).length;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Panel(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.groups_rounded, color: Look.bronze),
                          SizedBox(width: 10),
                          Text(
                            'Set the table',
                            style: TextStyle(fontFamily: 'Cinzel', fontSize: 22, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'One device, passed around. Any seat can be a bot.',
                        style: TextStyle(color: Colors.white60),
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 3, label: Text('3 players')),
                          ButtonSegment(value: 4, label: Text('4 players')),
                        ],
                        selected: {players},
                        onSelectionChanged: (v) => update(() => players = v.first),
                      ),
                      const SizedBox(height: 12),
                      for (var i = 0; i < players; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: Look.player(i),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Look.bronze, width: 1.5),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: names[i],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white.withValues(alpha: 0.04),
                                    border: const OutlineInputBorder(),
                                    hintText: seats[i] == Seat.bot ? _botNames[i] : _humanNames[i],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SegmentedButton<Seat>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(value: Seat.human, icon: Icon(Icons.person), tooltip: 'Person'),
                                  ButtonSegment(value: Seat.bot, icon: Icon(Icons.smart_toy), tooltip: 'Bot'),
                                ],
                                selected: {seats[i]},
                                onSelectionChanged: (v) => update(() => seats[i] = v.first),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: seed,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.04),
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.tag),
                          labelText: 'Island number (optional)',
                          helperText: 'The same number always raises the same island.',
                        ),
                      ),
                      const SizedBox(height: 16),
                      ForgeButton(
                        label: humans == 0 ? 'Make at least one seat a person' : 'Raise the island',
                        icon: Icons.landscape_rounded,
                        onTap: humans == 0
                            ? null
                            : () {
                                Navigator.pop(sheetContext);
                                _startPassAndPlay();
                              },
                      ),
                      if (saved != null)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Starting a new match replaces your saved one.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white38, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Look.deepSea,
      body: Stack(
        children: [
          Positioned.fill(child: StormBackdrop(animation: storm)),
          // a dark wash from the left, so the headline reads over the island art
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: box.maxWidth < 900
                      ? const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x9904070A), Color(0x6604070A), Color(0xCC04070A)],
                        )
                      : const LinearGradient(
                          colors: [Color(0xDD04070A), Color(0x8804070A), Color(0x2204070A)],
                          stops: [0.15, 0.45, 0.75],
                        ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 900;
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 56 : 20, vertical: 18),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1160),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Rise(order: 0, child: _topBar(wide)),
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: wide ? box.maxHeight * 0.78 : 0),
                            child: Center(
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: wide ? 24 : 28),
                                child: Rise(order: 1, child: _hero(wide)),
                              ),
                            ),
                          ),
                          if (saved == null) ...[const _Ornament(), SizedBox(height: wide ? 64 : 44)],
                          if (saved != null) ...[
                            Rise(order: 2, child: _continueCard(wide)),
                            SizedBox(height: wide ? 64 : 44),
                            const _Ornament(),
                            SizedBox(height: wide ? 64 : 44),
                          ],
                          Rise(order: 3, child: _modes(wide)),
                          SizedBox(height: wide ? 64 : 44),
                          const _Ornament(),
                          SizedBox(height: wide ? 64 : 44),
                          Rise(order: 4, child: _features(wide)),
                          SizedBox(height: wide ? 72 : 48),
                          Rise(order: 5, child: _footer()),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static const _heading = TextStyle(
    fontFamily: 'Cinzel',
    fontSize: 26,
    fontWeight: FontWeight.w700,
    color: Look.parchment,
    height: 1.2,
  );
  static final _body = TextStyle(fontSize: 15.5, height: 1.55, color: Look.parchment.withValues(alpha: 0.68));

  Widget _topBar(bool wide) {
    final name = Prefs.name.value.trim();
    return Row(
      children: [
        _Crest(animation: storm),
        const SizedBox(width: 12),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'Stormbound Isles',
              style: TextStyle(
                fontFamily: 'Cinzel',
                fontWeight: FontWeight.w700,
                letterSpacing: wide ? 2 : 1,
                fontSize: wide ? 18 : 15,
                color: Look.parchment,
              ),
            ),
          ),
        ),
        TextButton.icon(
          onPressed: _editName,
          style: TextButton.styleFrom(foregroundColor: Look.parchment.withValues(alpha: 0.85)),
          icon: const Icon(Icons.sailing, size: 18, color: Look.bronze),
          label: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 160 : 70),
            child: Text(name.isEmpty ? (wide ? 'Set your name' : 'Name') : name, overflow: TextOverflow.ellipsis),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: Prefs.sound,
          builder: (context, on, _) => IconButton(
            tooltip: on ? 'Sound on' : 'Sound off',
            onPressed: () => Prefs.sound.value = !on,
            icon: Icon(
              on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              color: Look.parchment.withValues(alpha: 0.7),
            ),
          ),
        ),
        IconButton(
          tooltip: 'How to play',
          onPressed: () => showRulesSheet(context),
          icon: Icon(Icons.menu_book_rounded, color: Look.parchment.withValues(alpha: 0.7)),
        ),
      ],
    );
  }

  Widget _hero(bool wide) {
    final align = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    final textAlign = wide ? TextAlign.start : TextAlign.center;
    final room = Prefs.islesRoom.value;
    final text = Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Flourish(text: 'A game of islands and disasters'),
        const SizedBox(height: 14),
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF6EDD6), Color(0xFFE2C27F), Look.bronze],
            stops: [0.0, 0.6, 1.0],
          ).createShader(r),
          child: Text(
            'Build. Trade.\nSurvive the storm.',
            textAlign: textAlign,
            style: TextStyle(
              fontFamily: 'Cinzel',
              color: Colors.white,
              fontSize: wide ? 50 : 31,
              height: 1.14,
              fontWeight: FontWeight.w700,
              shadows: const [Shadow(color: Colors.black, blurRadius: 18, offset: Offset(0, 4))],
            ),
          ),
        ),
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 470),
          child: Text(
            'Settle a hex island, trade with your rivals and race to ${Rules.targetPoints} points, '
            'while Floods, Volcanoes and the Apocalypse tear the map apart.',
            textAlign: textAlign,
            style: _body.copyWith(fontSize: 17, shadows: const [Shadow(color: Colors.black, blurRadius: 10)]),
          ),
        ),
        const SizedBox(height: 32),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          alignment: wide ? WrapAlignment.start : WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ForgeButton(
              key: const Key('playOnline'),
              label: 'Quick Match',
              icon: Icons.public,
              big: true,
              onTap: () => _online(OnlineGo.quick),
            ),
            ForgeButton(
              key: const Key('soloBots'),
              label: 'Play vs bots',
              icon: Icons.smart_toy_rounded,
              metal: Metal.iron,
              big: true,
              onTap: _solo,
            ),
          ],
        ),
        if (room.isNotEmpty) ...[
          const SizedBox(height: 18),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                key: const Key('rejoin'),
                style: TextButton.styleFrom(
                  foregroundColor: Look.ember,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => _online(OnlineGo.rejoin, room),
                icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
                label: Text('Back to your online table  $room'),
              ),
              IconButton(
                tooltip: 'Forget it',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => Prefs.islesRoom.value = ''),
                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white30),
              ),
            ],
          ),
        ],
      ],
    );

    final island = _island(wide);
    if (!wide) return Column(children: [text, const SizedBox(height: 36), island]);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(flex: 10, child: text),
        const SizedBox(width: 40),
        Expanded(flex: 11, child: island),
      ],
    );
  }

  /// Today's island, drawn by the board itself, floating free over the sea with a soft
  /// glow under it: no frame around it.
  Widget _island(bool wide) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.62,
                    colors: [Look.bronze.withValues(alpha: 0.10), Colors.transparent],
                  ),
                ),
              ),
            ),
            AspectRatio(aspectRatio: 1.15, child: IslesBoard(game: dailyIsland, version: 0, preview: true)),
          ],
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(
                text: "Today's island  ",
                style: TextStyle(fontFamily: 'Cinzel', color: Look.bronze, letterSpacing: 1),
              ),
              TextSpan(
                text: '· solo games are played here, a new one every day',
                style: TextStyle(color: Look.parchment.withValues(alpha: 0.45)),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13),
        ),
      ],
    );
  }

  Widget _continueCard(bool wide) {
    final s = saved!;
    final g = savedGame!;
    var lead = 0;
    for (var p = 1; p < g.playerCount; p++) {
      if (g.points(p) > g.points(lead)) lead = p;
    }
    final status = g.phase == Phase.setup ? 'Placing first buildings' : 'Round ${g.round}';
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: const Color(0xCC14110E),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 14))],
      ),
      child: Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: wide ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your match',
                style: TextStyle(fontFamily: 'Cinzel', fontSize: 13, letterSpacing: 1.5, color: Look.bronze),
              ),
              const SizedBox(height: 2),
              Text(status, style: _heading.copyWith(fontSize: 22)),
            ],
          ),
          SizedBox(width: wide ? 40 : 0, height: wide ? 0 : 16),
          _ExpandIf(
            wide,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var p = 0; p < g.playerCount; p++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Sigil(p, g.players[p].name, size: 20),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 110,
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  g.players[p].name,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: p == lead ? FontWeight.w700 : FontWeight.w400,
                                    color: Look.parchment.withValues(alpha: p == lead ? 1 : 0.75),
                                  ),
                                ),
                              ),
                              if (s.seats[p] == Seat.bot)
                                const Padding(
                                  padding: EdgeInsets.only(left: 4),
                                  child: Icon(Icons.smart_toy, size: 13, color: Colors.white30),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              minHeight: 5,
                              value: (g.points(p) / Rules.targetPoints).clamp(0.0, 1.0),
                              color: Look.player(p),
                              backgroundColor: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 40,
                          child: Text(
                            '${g.points(p)}/${Rules.targetPoints}',
                            textAlign: TextAlign.end,
                            style: const TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: wide ? 36 : 0, height: wide ? 0 : 16),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ForgeButton(
                key: const Key('continueMatch'),
                label: 'Continue',
                icon: Icons.play_arrow_rounded,
                onTap: () => _open(TableScreen(config: s.config, seats: s.seats, actions: s.actions)),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const Key('endSaved'),
                style: TextButton.styleFrom(foregroundColor: Colors.white38),
                onPressed: _endSaved,
                child: const Text('End match'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _modes(bool wide) {
    final friends = Column(
      key: const Key('modeFriends'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Play with friends', style: _heading),
        const SizedBox(height: 10),
        const _Rule(width: 64),
        const SizedBox(height: 8),
        Text('Open a private room and send the code, or join a friend\'s room with theirs.', style: _body),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ForgeButton(
              key: const Key('createRoom'),
              label: 'Create a room',
              icon: Icons.add_home_work_rounded,
              onTap: () => _online(OnlineGo.create),
            ),
            SizedBox(
              width: 210,
              child: TextField(
                key: const Key('landingCode'),
                controller: roomCode,
                textCapitalization: TextCapitalization.characters,
                maxLength: 7,
                onSubmitted: (_) => _joinRoom(),
                style: const TextStyle(fontFamily: 'Cinzel', letterSpacing: 4, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  isDense: true,
                  counterText: '',
                  hintText: 'Room code',
                  hintStyle: TextStyle(letterSpacing: 1, color: Look.parchment.withValues(alpha: 0.3)),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.04),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Look.bronze.withValues(alpha: 0.6)),
                  ),
                  suffixIcon: IconButton(
                    key: const Key('joinRoom'),
                    tooltip: 'Join',
                    onPressed: _joinRoom,
                    icon: const Icon(Icons.arrow_forward_rounded, color: Look.bronze),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    final pass = Column(
      key: const Key('modePass'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Pass & play', style: _heading),
        const SizedBox(height: 10),
        const _Rule(width: 64),
        const SizedBox(height: 8),
        Text('Three or four seats around one screen. Mix people and bots, and pick any island.', style: _body),
        const SizedBox(height: 20),
        ForgeButton(label: 'Set the table', icon: Icons.groups_rounded, metal: Metal.iron, onTap: _passAndPlaySheet),
      ],
    );
    if (!wide) return Column(children: [friends, const SizedBox(height: 44), pass]);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: friends),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: VerticalDivider(width: 1, color: Look.bronze.withValues(alpha: 0.18)),
          ),
          Expanded(child: pass),
        ],
      ),
    );
  }

  Widget _features(bool wide) {
    final items = [
      (
        Icons.castle_rounded,
        'Build to ${Rules.targetPoints}',
        'Tunnels link your corners. Bunkers score ${Rules.bunkerPoints}, Strongholds score '
            '${Rules.strongholdPoints} and produce double.',
      ),
      (
        Icons.volcano_rounded,
        'Floods & Volcanoes',
        'A disaster every ${Rules.eventEvery} rounds, warned a round early. Some resources boom, others crash.',
      ),
      (
        Icons.dangerous_rounded,
        'The Apocalypse',
        'Grows likelier with every disaster. When it hits, every Stronghold falls to a Bunker.',
      ),
      (
        Icons.casino_rounded,
        'Roll a 7',
        'Move the totem and steal ${Rules.totemSteal} from a rival there. The next disaster hits its tile too.',
      ),
      (
        Icons.anchor_rounded,
        'Harbours & trade',
        'Bank at ${Rules.bankRate}:1, harbours at ${Rules.harbourRate}:1 or ${Rules.specialHarbourRate}:1, '
            'or strike a deal with a rival.',
      ),
      (
        Icons.explore_rounded,
        'Expeditions',
        'Each Stronghold sends one Expedition a turn to a tile beside it and brings back loot.',
      ),
    ];
    final columns = wide ? 3 : 1;
    return Column(
      crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Text('How the island fights back', style: _heading, textAlign: wide ? TextAlign.start : TextAlign.center),
        const SizedBox(height: 10),
        const _Rule(width: 64),
        const SizedBox(height: 32),
        LayoutBuilder(
          builder: (context, box) {
            final gap = wide ? 40.0 : 0.0;
            final w = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 32,
              children: [
                for (final (icon, title, text) in items)
                  SizedBox(
                    width: w,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Seal(icon),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontFamily: 'Cinzel',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15.5,
                                  color: Look.parchment,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(text, style: _body.copyWith(fontSize: 14.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _footer() {
    return Column(
      children: [
        Divider(color: Look.bronze.withValues(alpha: 0.12), height: 1),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                'Stormbound Isles · early build',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Look.parchment.withValues(alpha: 0.3), fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: () => showRulesSheet(context),
              style: TextButton.styleFrom(foregroundColor: Look.bronze),
              child: const Text('Full rules'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Blood red, for ending a match.
const _blood = Color(0xFFB3402A);

/// [Expanded] in a row, as it is in a column.
class _ExpandIf extends StatelessWidget {
  const _ExpandIf(this.expand, {required this.child});

  final bool expand;
  final Widget child;

  @override
  Widget build(BuildContext context) => expand ? Expanded(child: child) : child;
}

// ---- Pieces --------------------------------------------------------------------------------

/// A short bronze rule that thins out at both ends, like an engraved line.
class _Rule extends StatelessWidget {
  const _Rule({this.width = 64, this.flip = false});
  final double width;
  final bool flip;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: 1.4,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: flip
            ? [Look.bronze.withValues(alpha: 0), Look.bronze]
            : [Look.bronze, Look.bronze.withValues(alpha: 0)],
      ),
    ),
  );
}

/// Small Cinzel words between two engraved rules and lozenges: ⟡ text ⟡.
class _Flourish extends StatelessWidget {
  const _Flourish({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const _Rule(width: 28, flip: true),
      const SizedBox(width: 8),
      const _Lozenge(),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontFamily: 'Cinzel', fontSize: 13.5, letterSpacing: 1.6, color: Look.bronze),
        ),
      ),
      const SizedBox(width: 10),
      const _Lozenge(),
      const SizedBox(width: 8),
      const _Rule(width: 28),
    ],
  );
}

class _Lozenge extends StatelessWidget {
  const _Lozenge({this.size = 6});
  final double size;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: math.pi / 4,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Look.bronze,
        boxShadow: [BoxShadow(color: Look.bronze.withValues(alpha: 0.5), blurRadius: 6)],
      ),
    ),
  );
}

/// A centred divider between sections: rule, three lozenges, rule.
class _Ornament extends StatelessWidget {
  const _Ornament();

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      _Rule(width: 120, flip: true),
      SizedBox(width: 12),
      _Lozenge(size: 4),
      SizedBox(width: 8),
      _Lozenge(size: 8),
      SizedBox(width: 8),
      _Lozenge(size: 4),
      SizedBox(width: 12),
      _Rule(width: 120),
    ],
  );
}

/// An icon pressed into a round bronze seal.
class _Seal extends StatelessWidget {
  const _Seal(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const RadialGradient(colors: [Color(0xFF2A2119), Color(0xFF15110D)]),
      border: Border.all(color: Look.bronze.withValues(alpha: 0.55), width: 1.2),
      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3))],
    ),
    child: Icon(icon, size: 19, color: Look.bronze),
  );
}

/// The game's crest: a wave in a bronze ring, lit from below as if by a lantern.
class _Crest extends StatelessWidget {
  const _Crest({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final glow = 0.5 + 0.5 * math.sin(animation.value * math.pi * 2 * 3);
        return Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(colors: [Color(0xFF2E2720), Color(0xFF120E0B)]),
            border: Border.all(color: Look.bronze, width: 2.2),
            boxShadow: [
              BoxShadow(
                color: Look.ember.withValues(alpha: 0.12 + 0.18 * glow),
                blurRadius: 10 + 10 * glow,
              ),
              const BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 3)),
            ],
          ),
          child: const Icon(Icons.tsunami, color: Look.parchment, size: 26),
        );
      },
    );
  }
}
