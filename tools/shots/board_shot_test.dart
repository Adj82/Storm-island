// Renders the board with its art to PNG files, to look at it without running the app.
//
//   flutter test tools/shots/board_shot_test.dart
//
// Writes tools/art/out/shots/*.png (git-ignored). Not part of the test suite.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Action;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/core/app.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/art.dart';
import 'package:stormbound_client/isles_ui/board.dart';
import 'package:stormbound_client/isles_ui/online_play.dart';
import 'package:stormbound_client/isles_ui/start_screen.dart';
import 'package:stormbound_client/isles_ui/table.dart';
import 'package:stormbound_client/isles_ui/table_screen.dart';
import 'package:stormbound_client/online/online_service.dart';
import 'package:stormbound_client/online/store.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(rootBundle.load(f));
  }
  await loader.load();
}

/// A game some way in: bots play [moves] moves from [seed].
Game played(int seed, int moves) {
  final g = Game(GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']));
  for (var i = 0; i < moves && !g.isOver; i++) {
    g.apply(Bot(g.actor).decide(g));
  }
  return g;
}

Future<void> shoot(WidgetTester tester, String name, Game g, Size size, {BoardTargets targets = BoardTargets.none}) =>
    shootWidget(
      tester,
      name,
      size,
      ColoredBox(
        color: Colors.black,
        child: IslesBoard(game: g, version: 1, targets: targets),
      ),
    );

Future<void> shootWidget(
  WidgetTester tester,
  String name,
  Size size,
  Widget child, {
  Future<void> Function()? then,
}) async {
  final key = GlobalKey();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(const SizedBox()); // close any dialog the last shot left open
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: stormboundTheme(),
      // round the navigator, so dialogs are in the picture too
      builder: (context, nav) => RepaintBoundary(key: key, child: nav),
      // keyed by the shot, so each one starts fresh instead of reusing the last one's state
      home: KeyedSubtree(key: ValueKey(name), child: child),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (then != null) {
    await then();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('tools/art/out/shots/$name.png');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Shoots the animation [after] seconds after [act] changes [g] on a board already showing it.
Future<void> shootFx(WidgetTester tester, String name, Game g, Action act, List<double> after) async {
  final key = GlobalKey();
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  Widget board(int version) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: RepaintBoundary(
      key: key,
      child: ColoredBox(
        color: Colors.black,
        child: IslesBoard(game: g, version: version),
      ),
    ),
  );
  await tester.pumpWidget(board(1));
  await tester.pump(const Duration(milliseconds: 100));
  g.apply(act);
  await tester.pumpWidget(board(2));
  var at = 0.0;
  for (final t in after) {
    await tester.pump(Duration(milliseconds: ((t - at) * 1000).round()));
    at = t;
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('tools/art/out/shots/${name}_${(t * 1000).round()}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}

/// Plays bots from [seed] until [want] (shown the game after the move) likes the next move;
/// returns the game before it and that move.
(Game, Action) upTo(int seed, bool Function(Game after, Action a) want) {
  final config = GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']);
  final g = Game(config);
  final done = <Action>[];
  for (var i = 0; i < 2000; i++) {
    final a = Bot(g.actor).decide(g);
    if (i > 60 && want(Game.replay(config, [...done, a]), a)) return (g, a);
    g.apply(a);
    done.add(a);
  }
  throw StateError('never found');
}

/// The game just before the move that makes a [kind] strike, and that move.
(Game, Action) strike(int seed, EventKind kind) {
  final config = GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']);
  final g = Game(config);
  final done = <Action>[];
  for (var i = 0; i < 3000 && !g.isOver; i++) {
    final a = Bot(g.actor).decide(g);
    final last = g.lastEvent;
    g.apply(a);
    done.add(a);
    if (!identical(g.lastEvent, last) && g.lastEvent?.kind == kind) {
      return (Game.replay(config, done.sublist(0, done.length - 1)), a);
    }
  }
  throw StateError('no $kind');
}

/// A bot game played until [want] holds.
Game until(int seed, bool Function(Game g) want) {
  final g = Game(GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']));
  for (var i = 0; i < 4000 && !g.isOver; i++) {
    g.apply(Bot(g.actor).decide(g));
    if (want(g)) return g;
  }
  throw StateError('never found');
}

void main() {
  testWidgets('board shots', (tester) async {
    await tester.runAsync(() async {
      await loadFont('Roboto', ['assets/fonts/Roboto-Regular.ttf', 'assets/fonts/Roboto-Bold.ttf']);
      await loadFont('Cinzel', ['assets/fonts/Cinzel-Bold.ttf']);
      await loadFont('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
      await IslesArt.instance.load();
    });
    expect(IslesArt.instance.ready, isTrue);
    for (final size in [const Size(1600, 1000), const Size(420, 860)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(debugShowCheckedModeBanner: false, theme: stormboundTheme(), home: const IslesHomeScreen()),
      );
      final ctx = tester.element(find.byType(IslesHomeScreen));
      await tester.runAsync(() => precacheImage(const AssetImage('assets/isles/board/island.webp'), ctx));
      await shootWidget(tester, 'start_${size.width.round()}', size, const IslesHomeScreen());
    }
    final mid = played(5, 160);
    await shoot(tester, 'midgame_1600', mid, const Size(1600, 1000));
    await shoot(tester, 'midgame_phone', mid, const Size(420, 860));
    final late = played(9, 420);
    await shoot(tester, 'lategame_1600', late, const Size(1600, 1000));
    final table = TableScreen(
      config: GameConfig(seed: 5, names: ['Ana', 'Bo', 'Cy', 'Di']),
      seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
      autoplay: 160,
      save: false,
    );
    await shootWidget(tester, 'table_1600', const Size(1600, 1000), table);
    await shootWidget(tester, 'table_phone', const Size(420, 860), table);
    await shootWidget(
      tester,
      'game_over',
      const Size(1600, 1000),
      TableScreen(
        config: GameConfig(seed: 5, names: ['Ana', 'Bo', 'Cy', 'Di']),
        seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
        autoplay: 6000,
        save: false,
      ),
    );
    // online: the start, then a private room with friends in it
    final store = MemoryRoomStore();
    OnlineService device(String uid) =>
        OnlineService(store.as(uid), clock: () => 1000000, random: math.Random(uid.hashCode));
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await shootWidget(
      tester,
      'online_home',
      const Size(1600, 1000),
      OnlinePlayScreen(go: OnlineGo.create, service: device('me')),
      then: settle,
    );
    await shootWidget(
      tester,
      'online_room',
      const Size(1600, 1000),
      OnlinePlayScreen(go: OnlineGo.create, service: device('host')),
      then: () async {
        await settle();
        await tester.enterText(find.byKey(const Key('nameField')), 'Asha');
        await tester.pump();
        await tester.tap(find.byKey(const Key('nameGo')));
        await settle();
        final code = tester.widget<SelectableText>(find.byKey(const Key('roomCode'))).data!;
        await tester.runAsync(() async => device('ben').joinRoom(code, 'Ben'));
        await settle();
        await tester.tap(find.byKey(const Key('addBot')));
        await settle();
      },
    );
    await shootWidget(
      tester,
      'rules',
      const Size(1600, 1000),
      TableScreen(
        config: GameConfig(seed: 5, names: ['Ana', 'Bo', 'Cy', 'Di']),
        seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
        autoplay: 160,
        save: false,
      ),
      then: () => tester.tap(find.byTooltip('Rules')),
    );
    // the market, on the first human's turn after a roll
    final config = GameConfig(seed: 5, names: ['Ana', 'Bo', 'Cy', 'Di']);
    final probe = Game(config);
    final bots = <int, Bot>{}; // one per seat, kept, as the table keeps them
    var moves = 0;
    while (moves < 120 || !(probe.actor == 0 && probe.rolled && probe.phase == Phase.play && probe.offer == null)) {
      probe.apply((bots[probe.actor] ??= Bot(probe.actor)).decide(probe));
      moves++;
    }
    await shootWidget(
      tester,
      'market',
      const Size(1600, 1000),
      TableScreen(
        config: config,
        seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
        autoplay: moves,
        save: false,
      ),
      then: () => tester.tap(find.text('Trade')),
    );
    // an offer from Ana to Bo, both at this device: Bo takes it and opens the counter-offer
    final offerAt = Game(config);
    final sofar = <Action>[];
    final seatBots = <int, Bot>{};
    while (sofar.length < 60 || !(offerAt.actor == 0 && offerAt.rolled && offerAt.offer == null)) {
      final a = (seatBots[offerAt.actor] ??= Bot(offerAt.actor)).decide(offerAt);
      offerAt.apply(a);
      sofar.add(a);
    }
    final give = Resource.values.firstWhere((r) => offerAt.players[0].hand[r] > 0);
    final want = Resource.values.firstWhere((r) => r != give && offerAt.players[1].hand[r] > 0);
    sofar.add(OfferTrade(0, 1, Bag({give: 1}), Bag({want: 1})));
    await shootWidget(
      tester,
      'counter',
      const Size(1600, 1000),
      TableScreen(
        config: config,
        seats: const [Seat.human, Seat.human, Seat.bot, Seat.bot],
        actions: sofar,
        save: false,
      ),
      then: () async {
        await tester.tap(find.textContaining('I am '));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.textContaining('Counter ('));
      },
    );
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => precacheImage(const AssetImage('assets/isles/board/island.webp'), tester.binding.rootElement!),
    );
    await shootWidget(
      tester,
      'pass_curtain',
      const Size(1600, 1000),
      TableScreen(
        config: GameConfig(seed: 5, names: ['Ana', 'Bo', 'Cy', 'Di']),
        seats: const [Seat.human, Seat.human, Seat.bot, Seat.bot],
        autoplay: 40,
        save: false,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    // a harvest: a roll that pays at least 3 players
    final (harvest, roll) = upTo(5, (after, a) {
      if (a is! Roll) return false;
      final s = after.dice!.$1 + after.dice!.$2;
      return s != 7 && after.production(s).where((b) => !b.isEmpty).length >= 3;
    });
    await shootFx(tester, 'fx_harvest', harvest, roll, [0.5, 1.0]);
    // a volcano erupting, and the land it leaves smoking
    for (final seed in [1, 2, 3, 4, 5, 6, 7, 8]) {
      try {
        final (before, act) = strike(seed, EventKind.volcano);
        await shootFx(tester, 'fx_eruption', before, act, [0.35, 0.9, 4.5]);
        break;
      } on StateError {
        continue;
      }
    }
    for (final seed in [1, 2, 3, 4, 5, 6, 7, 8]) {
      try {
        final (before, act) = strike(seed, EventKind.flood);
        await shootFx(tester, 'fx_flood', before, act, [0.4, 0.9, 3.5]);
        break;
      } on StateError {
        continue;
      }
    }
    for (final seed in [1, 2, 3, 4, 5, 6, 7, 8]) {
      try {
        final (before, act) = strike(seed, EventKind.reckoning);
        await shootFx(tester, 'fx_reckoning', before, act, [0.5, 1.2]);
        break;
      } on StateError {
        continue;
      }
    }
    final (builder, build) = upTo(7, (g, a) => a is BuildInn || a is BuildGuildhall);
    await shootFx(tester, 'fx_build', builder, build, [0.25]);
    await tester.pumpWidget(const SizedBox());
    for (final seed in [1, 2, 3, 4, 5, 6]) {
      try {
        final volcano = until(seed, (g) => g.next?.kind == EventKind.volcano);
        await shoot(tester, 'volcano_warning', volcano, const Size(1600, 1000));
        break;
      } on StateError {
        continue;
      }
    }
    for (final seed in [1, 2, 3, 4, 5, 6, 7, 8]) {
      try {
        final ruined = until(seed, (g) => g.ruins.length >= 2);
        await shoot(tester, 'ruins', ruined, const Size(1600, 1000));
        break;
      } on StateError {
        continue;
      }
    }
    final setup = played(2, 3);
    await shoot(
      tester,
      'setup_targets',
      setup,
      const Size(1400, 900),
      targets: BoardTargets(
        corners: {
          for (final v in setup.allVertices)
            if (setup.spotFree(v)) v,
        },
      ),
    );
  });
}
