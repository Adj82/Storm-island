/// The landing page: today's island in the middle of the sea under the storm, every way to play
/// laid over it, and the camera diving into the island when a match starts.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/prefs.dart';
import '../isles/isles.dart';
import 'account_screen.dart';
import 'board3d.dart' show prefetchBoard3D;
import 'crest.dart';
import 'fx.dart';
import 'island_scene.dart';
import 'look.dart';
import 'online_play.dart';
import 'rules_sheet.dart';
import 'sounds.dart';
import 'table.dart';
import 'table_screen.dart';
import 'tutorial.dart';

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

class _IslesHomeScreenState extends State<IslesHomeScreen> with TickerProviderStateMixin {
  /// The storm's slow loop: the camera's breathing, the rain, the crest (30 steps a second: see
  /// [SlowLoop]).
  final storm = SlowLoop(period: const Duration(seconds: 14));

  /// The dive into the island when a match starts: the menus fade, the camera goes in.
  late final AnimationController launch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );

  /// What the page says while the camera dives (where the player is going).
  String caption = '';

  // Pass & play setup.
  int players = 4;
  final seats = [Seat.human, Seat.human, Seat.bot, Seat.bot];
  final names = [for (var i = 0; i < Rules.maxPlayers; i++) TextEditingController()];
  final seed = TextEditingController();

  final roomCode = TextEditingController();
  final daily = _islandOfTheDay();

  SavedTable? saved;
  Game? savedGame;

  /// How far the page has scrolled: the sea dims behind the sections below the hero.
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadSaved();
    // the 3D board's models download quietly while the player picks a match
    _prefetch = Timer(const Duration(seconds: 3), prefetchBoard3D);
  }

  Timer? _prefetch;

  void _loadSaved() {
    saved = SavedTable.tryParse(Prefs.islesMatch.value);
    final s = saved;
    savedGame = s == null ? null : Game.replay(s.config, s.actions);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    storm.attach(context);
  }

  @override
  void dispose() {
    _prefetch?.cancel();
    storm.dispose();
    launch.dispose();
    scroll.dispose();
    for (final n in names) {
      n.dispose();
    }
    seed.dispose();
    roomCode.dispose();
    super.dispose();
  }

  /// Opens [screen]. A match (or the way to one) is reached by diving into the island: the page
  /// fades away, the camera goes in slowly, and the screen fades in over the island, saying
  /// [dive] meanwhile. Coming back, the camera pulls out again.
  Future<void> _open(Widget screen, {String? dive}) async {
    if (launch.value > 0) return; // already on the way
    final diving = dive != null;
    if (diving) {
      setState(() => caption = dive);
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        launch.value = 1;
      } else {
        await launch.forward(from: 0);
      }
      if (!mounted) return;
    }
    final result = await Navigator.of(context).push(
      PageRouteBuilder<Object?>(
        transitionDuration: Duration(milliseconds: diving ? 700 : 450),
        reverseTransitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => screen,
        transitionsBuilder: (_, a, _, child) => diving
            ? FadeTransition(
                opacity: CurvedAnimation(parent: a, curve: Curves.easeInOut),
                child: child,
              )
            : FadeTransition(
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
    if (!mounted) return;
    setState(_loadSaved);
    if (diving) unawaited(launch.animateBack(0, duration: const Duration(milliseconds: 1400)));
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

  BotLevel get _level => BotLevel.values.asNameMap()[Prefs.botLevel.value] ?? BotLevel.normal;

  /// Solo matches are played on today's island, against bots of the chosen level.
  void _solo() {
    final n = Prefs.soloPlayers.value.clamp(Rules.minPlayers, Rules.maxPlayers);
    final chosen = [Seat.human, for (var i = 1; i < n; i++) Seat.bot];
    final config = GameConfig(seed: daily, names: [_me, for (var i = 1; i < n; i++) _botNames[i]]);
    _open(
      TableScreen(config: config, seats: chosen, levels: List.filled(n, _level)),
      dive: 'Raising the island',
    );
  }

  /// The tutorial: a guided match against two Easy bots on a fixed island.
  void _tutorial() => _open(TutorialScreen(name: _me), dive: 'Raising the island');

  void _soloSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) {
          final level = _level;
          return Center(
            heightFactor: 1,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Panel(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.smart_toy_rounded, color: Look.bronze),
                          SizedBox(width: 10),
                          Text(
                            'Play vs bots',
                            style: TextStyle(fontFamily: 'Cinzel', fontSize: 22, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text("Today's island, you against the bots.", style: TextStyle(color: Colors.white60)),
                      const SizedBox(height: 18),
                      const Text('Players', style: TextStyle(color: Colors.white70)),
                      const SizedBox(height: 6),
                      SegmentedButton<int>(
                        key: const Key('soloPlayers'),
                        segments: const [
                          ButtonSegment(value: 3, label: Text('You + 2 bots')),
                          ButtonSegment(value: 4, label: Text('You + 3 bots')),
                        ],
                        selected: {Prefs.soloPlayers.value},
                        onSelectionChanged: (v) => setSheet(() => Prefs.soloPlayers.value = v.first),
                      ),
                      const SizedBox(height: 16),
                      const Text('Bot level', style: TextStyle(color: Colors.white70)),
                      const SizedBox(height: 6),
                      SegmentedButton<BotLevel>(
                        key: const Key('botLevel'),
                        segments: [for (final l in BotLevel.values) ButtonSegment(value: l, label: Text(l.label))],
                        selected: {level},
                        onSelectionChanged: (v) => setSheet(() => Prefs.botLevel.value = v.first.name),
                      ),
                      const SizedBox(height: 8),
                      Text(level.text, style: const TextStyle(color: Colors.white54, fontSize: 13)),
                      const SizedBox(height: 18),
                      ForgeButton(
                        key: const Key('soloGo'),
                        label: 'Raise the island',
                        icon: Icons.landscape_rounded,
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _solo();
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

  void _startPassAndPlay() {
    final chosen = seats.take(players).toList();
    final fallback = _defaultNames(chosen);
    final config = GameConfig(
      seed: int.tryParse(seed.text.trim()) ?? DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
      names: [for (var i = 0; i < players; i++) names[i].text.trim().isEmpty ? fallback[i] : names[i].text.trim()],
    );
    _open(
      TableScreen(config: config, seats: chosen, levels: List.filled(players, _level)),
      dive: 'Raising the island',
    );
  }

  void _online(OnlineGo go, [String? code]) => _open(
    OnlinePlayScreen(go: go, code: code),
    dive: switch (go) {
      OnlineGo.quick => 'Seeking rivals',
      OnlineGo.create => 'Opening your room',
      _ => 'Sailing to the table',
    },
  );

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
              child: SingleChildScrollView(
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
                        if (seats.take(players).contains(Seat.bot)) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Text('Bots play', style: TextStyle(color: Colors.white70)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: SegmentedButton<BotLevel>(
                                  segments: [
                                    for (final l in BotLevel.values) ButtonSegment(value: l, label: Text(l.label)),
                                  ],
                                  selected: {_level},
                                  onSelectionChanged: (v) => update(() => Prefs.botLevel.value = v.first.name),
                                ),
                              ),
                            ],
                          ),
                        ],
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
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // the menus fade away first as the camera starts its dive, and come back last
    final shown = ReverseAnimation(
      CurvedAnimation(
        parent: launch,
        curve: const Interval(0, 0.22, curve: Curves.easeIn),
      ),
    );
    return Scaffold(
      backgroundColor: Look.deepSea,
      body: Stack(
        children: [
          Positioned.fill(
            child: HomeScene(drift: storm, launch: launch),
          ),
          Positioned.fill(child: StormWeather(animation: storm)),
          Positioned.fill(
            child: FadeTransition(
              opacity: shown,
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // dark at the top and bottom, where the words are; clear over the island
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xDD04070A), Color(0x0004070A), Color(0x0004070A), Color(0xE604070A)],
                          stops: [0, 0.3, 0.62, 1],
                        ),
                      ),
                    ),
                    // the scene dims as the page scrolls on to the sections below
                    ListenableBuilder(
                      listenable: scroll,
                      builder: (context, _) {
                        final h = MediaQuery.sizeOf(context).height;
                        final off = scroll.hasClients ? scroll.offset : 0.0;
                        final k = (off / (h * 0.6)).clamp(0.0, 1.0);
                        return ColoredBox(color: const Color(0xFF04070A).withValues(alpha: 0.82 * k));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: AnimatedBuilder(
              animation: launch,
              builder: (context, child) => IgnorePointer(ignoring: launch.value > 0, child: child),
              child: FadeTransition(
                opacity: shown,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= 900;
                    // a phone held sideways: the title, the island and every way to play on the first screen
                    final short = isShortScreen(context);
                    final pad = wide ? 48.0 : (short ? 24.0 : 16.0);
                    final width = math.min(box.maxWidth - pad * 2, 1180.0);
                    return SingleChildScrollView(
                      controller: scroll,
                      padding: EdgeInsets.symmetric(horizontal: pad, vertical: 14),
                      child: Center(
                        child: SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Rise(order: 0, child: _topBar(wide, short: short)),
                              // the first screen: the title above the island, the ways to play below it
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: math.max(0, box.maxHeight - 28 - (short ? 44 : 52)),
                                ),
                                child: IntrinsicHeight(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Padding(
                                        padding: EdgeInsets.only(top: wide || short ? 0 : 14),
                                        child: Rise(order: 1, child: _title(wide, short: short)),
                                      ),
                                      SizedBox(height: wide ? 120 : (short ? 36 : 150)),
                                      Padding(
                                        padding: EdgeInsets.only(bottom: short ? 0 : 8),
                                        child: Rise(order: 2, child: _dock(wide, width, short: short)),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(height: wide ? 72 : 48),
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
            ),
          ),
          // while the camera dives: where the player is going
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 56),
                child: IgnorePointer(
                  child: _DiveCaption(launch: launch, text: caption),
                ),
              ),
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

  Widget _topBar(bool wide, {bool short = false}) {
    return Row(
      children: [
        StormCrest(size: short ? 44 : 52, animation: storm),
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
        AccountButton(wide: wide, onTap: () => _open(const AccountScreen())),
        // all the game's sound, effects and music together (the match and Settings split them);
        // a chime when it comes on, so the tap is heard
        ListenableBuilder(
          listenable: Listenable.merge([Prefs.sound, Prefs.music]),
          builder: (context, _) {
            final on = Prefs.sound.value || Prefs.music.value;
            return IconButton(
              key: const Key('homeSound'),
              tooltip: on ? 'Sound on' : 'Sound off',
              onPressed: () {
                Prefs.sound.value = !on;
                Prefs.music.value = !on;
                if (!on) unawaited(SoundFx.play('isles_turn', volume: 0.6));
              },
              icon: Icon(
                on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                color: Look.parchment.withValues(alpha: 0.7),
              ),
            );
          },
        ),
        IconButton(
          tooltip: 'How to play',
          onPressed: () => showRulesSheet(context),
          icon: Icon(Icons.menu_book_rounded, color: Look.parchment.withValues(alpha: 0.7)),
        ),
      ],
    );
  }

  /// Above the island: the game's line and what it is about.
  Widget _title(bool wide, {bool short = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Flourish(text: 'A game of islands and disasters', small: !wide),
        SizedBox(height: short ? 6 : 12),
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF6EDD6), Color(0xFFE2C27F), Look.bronze],
            stops: [0.0, 0.6, 1.0],
          ).createShader(r),
          child: Text(
            wide || short ? 'Build. Trade. Survive the storm.' : 'Build. Trade.\nSurvive the storm.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Cinzel',
              color: Colors.white,
              fontSize: wide ? 46 : (short ? 26 : 30),
              height: 1.14,
              fontWeight: FontWeight.w700,
              shadows: const [Shadow(color: Colors.black, blurRadius: 18, offset: Offset(0, 4))],
            ),
          ),
        ),
        // sideways on a phone the line waits for the sections below, so the ways to play fit
        if (!short) ...[
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Text(
              'Settle a hex island, trade with your rivals and race to ${Rules.targetPoints} points, '
              'while Floods, Volcanoes and the Reckoning tear the map apart.',
              textAlign: TextAlign.center,
              style: _body.copyWith(
                fontSize: wide ? 16.5 : 14.5,
                shadows: const [Shadow(color: Colors.black, blurRadius: 10)],
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Below the island: the saved match, every way to play, and the way back to an online table.
  Widget _dock(bool wide, double width, {bool short = false}) {
    final room = Prefs.islesRoom.value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (saved != null) ...[_continueCard(wide || short), SizedBox(height: wide ? 18 : (short ? 6 : 14))],
        _choices(wide, width, short: short),
        if (room.isNotEmpty) ...[
          const SizedBox(height: 10),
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
  }

  /// Every way to play, one tap each and nothing twice: five medallions in a row under the
  /// island, Quick Match in the middle (on a phone, three over two).
  Widget _choices(bool wide, double width, {bool short = false}) {
    final tutorial = _Choice(
      key: const Key('tutorial'),
      icon: Icons.school_rounded,
      title: 'Tutorial',
      line: Prefs.tutorialDone.value ? 'Learn step by step' : 'New here? Start here',
      primary: !Prefs.tutorialDone.value,
      small: !wide,
      onTap: _tutorial,
    );
    final bots = _Choice(
      key: const Key('soloBots'),
      icon: Icons.smart_toy_rounded,
      title: 'Play vs bots',
      line: 'Easy, Normal or Hard',
      small: !wide,
      onTap: _soloSheet,
    );
    final quick = _Choice(
      key: const Key('playOnline'),
      icon: Icons.public,
      title: 'Quick Match',
      line: 'Rivals from anywhere',
      primary: true,
      big: true,
      small: !wide,
      onTap: () => _online(OnlineGo.quick),
    );
    final friends = _Choice(
      key: const Key('modeFriends'),
      icon: Icons.vpn_key_rounded,
      title: 'Friends',
      line: 'Private room by code',
      small: !wide,
      onTap: _friendsSheet,
    );
    final pass = _Choice(
      key: const Key('modePass'),
      icon: Icons.groups_rounded,
      title: 'Pass & play',
      line: 'One shared screen',
      small: !wide,
      onTap: _passAndPlaySheet,
    );
    // a wide screen, or a phone held sideways: all five in one row
    if (wide || short) {
      return Center(
        child: SizedBox(
          width: math.min(width, 1000),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final c in [tutorial, bots, quick, friends, pass]) Expanded(child: c),
            ],
          ),
        ),
      );
    }
    final third = (math.min(width, 460) / 3).floorToDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final c in [bots, quick, friends]) SizedBox(width: third, child: c),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final c in [tutorial, pass]) SizedBox(width: third, child: c),
          ],
        ),
      ],
    );
  }

  void _friendsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
        child: Center(
          heightFactor: 1,
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Panel(
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.vpn_key_rounded, color: Look.bronze),
                        SizedBox(width: 10),
                        Text(
                          'Play with friends',
                          style: TextStyle(fontFamily: 'Cinzel', fontSize: 22, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      "Open a private room and send the code, or join a friend's room with theirs.",
                      style: TextStyle(color: Colors.white60),
                    ),
                    const SizedBox(height: 18),
                    ForgeButton(
                      key: const Key('createRoom'),
                      label: 'Create a room',
                      icon: Icons.add_home_work_rounded,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _online(OnlineGo.create);
                      },
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('landingCode'),
                      controller: roomCode,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 7,
                      onSubmitted: (_) => _joinRoom(),
                      style: const TextStyle(fontFamily: 'Cinzel', letterSpacing: 4, fontWeight: FontWeight.w700),
                      decoration: InputDecoration(
                        isDense: true,
                        counterText: '',
                        hintText: "Friend's room code",
                        hintStyle: TextStyle(letterSpacing: 1, color: Look.parchment.withValues(alpha: 0.3)),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.04),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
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
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The saved match, in one slim line over the ways to play: who leads, and Continue.
  Widget _continueCard(bool wide) {
    final s = saved!;
    final g = savedGame!;
    final status = g.phase == Phase.setup ? 'Placing first buildings' : 'Round ${g.round}';
    final standings = Wrap(
      spacing: 12,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (var p = 0; p < g.playerCount; p++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Sigil(p, g.players[p].name, size: 18),
              const SizedBox(width: 5),
              Text(
                '${g.publicPoints(p)}',
                style: TextStyle(color: Look.parchment.withValues(alpha: 0.8), fontWeight: FontWeight.w700),
              ),
            ],
          ),
      ],
    );
    final label = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        const Text(
          'Your match',
          style: TextStyle(fontFamily: 'Cinzel', fontSize: 12, letterSpacing: 1.5, color: Look.bronze),
        ),
        Text(status, style: _heading.copyWith(fontSize: 17)),
      ],
    );
    final go = ForgeButton(
      key: const Key('continueMatch'),
      label: 'Continue',
      icon: Icons.play_arrow_rounded,
      onTap: () => _open(
        TableScreen(config: s.config, seats: s.seats, actions: s.actions, levels: s.levels),
        dive: 'Back to the island',
      ),
    );
    final end = TextButton(
      key: const Key('endSaved'),
      style: TextButton.styleFrom(foregroundColor: Colors.white38),
      onPressed: _endSaved,
      child: const Text('End match'),
    );
    return Center(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: wide ? 22 : 16, vertical: wide ? 10 : 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(wide ? 40 : 22),
          color: const Color(0xB814110E),
          border: Border.all(color: Look.bronze.withValues(alpha: 0.35)),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 30, offset: Offset(0, 10))],
        ),
        child: wide
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [label, const SizedBox(width: 26), standings, const SizedBox(width: 26), go, end],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  label,
                  const SizedBox(height: 8),
                  standings,
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [go, end],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _features(bool wide) {
    final items = [
      (
        Icons.castle_rounded,
        'Build to ${Rules.targetPoints}',
        'Passages link your corners. Inns score ${Rules.innPoints}, Guildhalls score '
            '${Rules.guildhallPoints} and produce double.',
      ),
      (
        Icons.volcano_rounded,
        'Floods & Volcanoes',
        'A disaster every ${Rules.eventEvery} rounds, warned a round early. Some resources boom, others crash.',
      ),
      (
        Icons.dangerous_rounded,
        'The Reckoning',
        'Grows likelier with every disaster. When it hits, every Guildhall falls to an Inn.',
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
        'Each Guildhall sends one Expedition a turn to a tile beside it and brings back loot.',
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
  const _Flourish({required this.text, this.small = false});
  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Rule(width: small ? 16 : 28, flip: true),
      const SizedBox(width: 8),
      const _Lozenge(),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Cinzel',
            fontSize: small ? 11.5 : 13.5,
            letterSpacing: small ? 1.1 : 1.6,
            color: Look.bronze,
          ),
        ),
      ),
      const SizedBox(width: 10),
      const _Lozenge(),
      const SizedBox(width: 8),
      _Rule(width: small ? 16 : 28),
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

/// One way to play: a bronze medallion with its name and a line under it, on a soft glow that
/// brightens and lifts under the pointer. No frame round it.
class _Choice extends StatefulWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.line,
    required this.onTap,
    this.primary = false,
    this.big = false,
    this.small = false,
  });

  final IconData icon;
  final String title;
  final String line;
  final VoidCallback onTap;

  /// Gold, not dark: the way most players will want.
  final bool primary;

  /// A larger medallion, for the middle of the row.
  final bool big;

  /// Phone size.
  final bool small;

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final gold = widget.primary;
    final seal = (widget.small ? 48.0 : 62.0) + (widget.big ? (widget.small ? 8 : 14) : 0);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          label: widget.title,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(0, hover ? -4 : 0, 0),
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: widget.small ? 6 : 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: seal,
                  height: seal,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: gold
                        ? const RadialGradient(
                            center: Alignment(-0.3, -0.4),
                            colors: [Color(0xFFF6D894), Color(0xFFC8963E), Color(0xFF6E4C1F)],
                          )
                        : const RadialGradient(
                            center: Alignment(-0.3, -0.4),
                            colors: [Color(0xFF3A2F24), Color(0xFF1B1611), Color(0xFF0E0B08)],
                          ),
                    border: Border.all(color: Look.bronze.withValues(alpha: gold ? 0.95 : 0.65), width: 1.6),
                    boxShadow: [
                      const BoxShadow(color: Colors.black87, blurRadius: 14, offset: Offset(0, 6)),
                      BoxShadow(
                        color: Look.bronze.withValues(alpha: hover ? 0.55 : (gold ? 0.28 : 0.0)),
                        blurRadius: hover ? 26 : 18,
                      ),
                    ],
                  ),
                  child: Icon(widget.icon, size: seal * 0.44, color: gold ? const Color(0xFF1A130A) : Look.bronze),
                ),
                SizedBox(height: widget.small ? 6 : 10),
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cinzel',
                    fontWeight: FontWeight.w700,
                    fontSize: (widget.small ? 13.5 : 16.5) + (widget.big ? 1.5 : 0),
                    color: gold ? const Color(0xFFF2D59A) : Look.parchment,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 8)],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: widget.small ? 11 : 13,
                    color: Look.parchment.withValues(alpha: hover ? 0.8 : 0.58),
                    shadows: const [Shadow(color: Colors.black, blurRadius: 6)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the page says while the camera dives into the island: a word of where the player is
/// going, in spaced capitals, over a thin bronze line that fills as the camera goes in.
class _DiveCaption extends StatelessWidget {
  const _DiveCaption({required this.launch, required this.text});

  final Animation<double> launch;
  final String text;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: launch,
    builder: (context, _) {
      final v = launch.value;
      if (v <= 0.3 || text.isEmpty) return const SizedBox();
      final fade = Curves.easeOut.transform(((v - 0.3) / 0.25).clamp(0.0, 1.0));
      final fill = Curves.easeInOut.transform(((v - 0.3) / 0.7).clamp(0.0, 1.0));
      return Opacity(
        opacity: fade,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text.toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Cinzel',
                fontSize: 15,
                letterSpacing: 6,
                fontWeight: FontWeight.w700,
                color: Look.parchment,
                shadows: [Shadow(color: Colors.black, blurRadius: 12)],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 180,
              height: 2,
              child: Stack(
                children: [
                  Container(color: Look.bronze.withValues(alpha: 0.18)),
                  FractionallySizedBox(
                    widthFactor: fill,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Look.bronze,
                        boxShadow: [BoxShadow(color: Look.bronze.withValues(alpha: 0.7), blurRadius: 8)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
