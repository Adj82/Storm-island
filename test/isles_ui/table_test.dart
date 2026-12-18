import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/core/prefs.dart';
import 'package:stormbound_client/isles_ui/chronicle.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/start_screen.dart';
import 'package:stormbound_client/isles_ui/table.dart';
import 'package:stormbound_client/isles_ui/table_screen.dart';

GameConfig config(int n) => GameConfig(seed: 3, names: [for (var i = 0; i < n; i++) 'P$i']);

/// Plays the human on the device with a bot's choice of move.
void humanMove(TableCubit t) => t.act(Bot(t.game.actor).decide(t.game));

void main() {
  testWidgets('pass & play hides hands until the right person takes the device', (tester) async {
    final t = TableCubit(
      config: config(4),
      seats: [Seat.bot, Seat.bot, Seat.human, Seat.human],
      botDelay: Duration.zero,
    );
    // the last seat places first
    expect(t.mustPass, isTrue);
    expect(t.me, isNull);
    t.takeDevice();
    expect(t.me, 3);
    humanMove(t); // Inn
    expect(t.mustPass, isFalse, reason: 'the same player places the Passage');
    humanMove(t); // Passage
    expect(t.game.actor, 2);
    expect(t.mustPass, isTrue);
    expect(t.me, isNull);
    t.takeDevice();
    humanMove(t);
    humanMove(t);
    // Bots place their Inns on their own, then it is P3's turn again, who still holds the device.
    for (var i = 0; i < 8 && t.game.actor != 2; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(t.game.actor, 2);
    expect(t.mustPass, isFalse);
    await t.close();
  });

  testWidgets('a counter-offer passes the device back to the player who made the offer', (tester) async {
    // bots play every seat until it is P0's turn, after the roll
    final probe = Game(config(4));
    final bots = <int, Bot>{};
    var moves = 0;
    while (moves < 40 || !(probe.actor == 0 && probe.rolled && !probe.placingTotem && probe.offer == null)) {
      probe.apply((bots[probe.actor] ??= Bot(probe.actor)).decide(probe));
      moves++;
    }
    final t = TableCubit(
      config: config(4),
      seats: [Seat.human, Seat.human, Seat.bot, Seat.bot],
      botDelay: Duration.zero,
      autoplay: moves,
    );
    final g = t.game;
    expect(g.actor, 0);
    if (t.mustPass) t.takeDevice();
    final hand0 = g.players[0].hand, hand1 = g.players[1].hand;
    hand0
      ..subtract(hand0.copy())
      ..add(Bag({Resource.wood: 2}));
    hand1
      ..subtract(hand1.copy())
      ..add(Bag({Resource.fish: 2}));
    expect(t.act(OfferTrade(0, 1, Bag({Resource.wood: 1}), Bag({Resource.fish: 2}))), isNull);
    expect(t.mustPass, isTrue);
    t.takeDevice();
    expect(t.me, 1);
    expect(t.act(CounterOffer(1, Bag({Resource.fish: 1}), Bag({Resource.wood: 1}))), isNull);
    expect(t.mustPass, isTrue, reason: 'P0 answers the counter');
    t.takeDevice();
    expect(t.me, 0);
    expect(t.act(AnswerOffer(0, accept: true)), isNull);
    expect(hand0.toJson(), {'wood': 1, 'fish': 1});
    expect(hand1.toJson(), {'wood': 1, 'fish': 1});
    await t.close();
  });

  testWidgets('a solo player never has to pass the device', (tester) async {
    final t = TableCubit(config: config(3), seats: [Seat.bot, Seat.human, Seat.bot], botDelay: Duration.zero);
    expect(t.mustPass, isFalse);
    expect(t.me, 1);
    expect(t.myMove, isFalse);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    expect(t.myMove, isTrue, reason: 'the bot placed its Inn and Passage');
    await t.close();
  });

  test('a saved match comes back exactly', () async {
    var json = '';
    final t = TableCubit(
      config: config(3),
      seats: [Seat.human, Seat.bot, Seat.bot],
      autoplay: 90,
      onSave: (s) => json = s,
    );
    final saved = SavedTable.tryParse(json)!;
    expect(saved.seats, [Seat.human, Seat.bot, Seat.bot]);
    final again = Game.replay(saved.config, saved.actions);
    expect(again.log, t.game.log);
    expect(
      SavedTable.tryParse(
        '{"v":1,"config":{"seed":1,"names":["a","b","c"]},"seats":[],"actions":[{"type":"roll","player":0}]}',
      ),
      isNull,
      reason: 'a save that no longer replays is dropped',
    );
    await t.close();
  });

  testWidgets('after a 7 the human is asked to move the totem, and the board draws it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Bots play every seat until the human seat (P0) has rolled a 7 for the second time,
    // so the totem is already on the island.
    final g = Game(config(3));
    final bots = [for (var i = 0; i < 3; i++) Bot(i)];
    var sevens = 0;
    var counted = false;
    while (!g.isOver) {
      // (anyone over the hand limit discards first)
      final ready = g.placingTotem && g.current == 0 && g.discarding.isEmpty;
      if (ready && !counted && ++sevens == 2) break;
      counted = ready;
      g.apply(bots[g.actor].decide(g));
    }
    expect(g.placingTotem, isTrue);
    expect(g.totem, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        home: TableScreen(
          config: config(3),
          seats: const [Seat.human, Seat.bot, Seat.bot],
          actions: g.history,
          save: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Tap any tile to move the totem'), findsOneWidget);
    expect(find.text('End turn'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the screens draw', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: IslesHomeScreen()));
    expect(find.text('Pass & play'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: TableScreen(
          config: config(4),
          seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
          autoplay: 150,
          save: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Round'), findsWidgets);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox()); // stop the bot timer
  });

  testWidgets('a human over the hand limit on a 7 discards through the dialog', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // bots play every seat until the human seat (P0) has to discard
    Game? found;
    for (var seed = 1; seed < 60 && found == null; seed++) {
      final g = Game(GameConfig(seed: seed, names: const ['P0', 'P1', 'P2']));
      final bots = [for (var i = 0; i < 3; i++) Bot(i)];
      while (!g.isOver && g.round < 40) {
        if (g.discarding.isNotEmpty && g.discarding.first == 0) {
          found = g;
          break;
        }
        g.apply(bots[g.actor].decide(g));
      }
    }
    expect(found, isNotNull);
    final g = found!;
    final owed = g.discardOwed[0]!;
    await tester.pumpWidget(
      MaterialApp(
        home: TableScreen(
          config: g.config,
          seats: const [Seat.human, Seat.bot, Seat.bot],
          actions: g.history,
          save: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Discard $owed cards'), findsOneWidget);
    await tester.tap(find.textContaining('Discard $owed cards'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Pick $owed more.'), findsOneWidget);
    // take cards with the pickers' + buttons until none are owed
    final more = find.byTooltip(RegExp('^More '));
    for (var i = 0; i < 60 && find.text('Ready.').evaluate().isEmpty; i++) {
      await tester.tap(more.at(i % more.evaluate().length), warnIfMissed: false);
      await tester.pump();
    }
    expect(find.text('Ready.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ready.'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a person who does not discard in time has cards picked at random', (tester) async {
    Game? found;
    for (var seed = 1; seed < 60 && found == null; seed++) {
      final g = Game(GameConfig(seed: seed, names: const ['P0', 'P1', 'P2']));
      final bots = [for (var i = 0; i < 3; i++) Bot(i)];
      while (!g.isOver && g.round < 40) {
        if (g.discarding.isNotEmpty && g.discarding.first == 0) {
          found = g;
          break;
        }
        g.apply(bots[g.actor].decide(g));
      }
    }
    final g = found!;
    final before = g.players[0].hand.total;
    final owed = g.discardOwed[0]!;
    final t = TableCubit(
      config: g.config,
      seats: const [Seat.human, Seat.bot, Seat.bot],
      actions: g.history,
      botDelay: const Duration(seconds: 100),
    );
    expect(t.discardSecondsLeft, inInclusiveRange(29, 30));
    await tester.pump(const Duration(seconds: 29));
    expect(t.game.discarding.firstOrNull, 0, reason: 'still time to choose');
    await tester.pump(const Duration(seconds: 2));
    expect(t.game.history.whereType<Discard>().last.player, 0);
    expect(t.game.players[0].hand.total, before - owed);
    await t.close();
  });

  testWidgets('the settings gear opens the in-match settings, and the chronicle opens beside the table', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TableScreen(
          config: config(4),
          seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
          autoplay: 120,
          save: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(ChronicleFeed), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Settings'), findsOneWidget);
    final hints = Prefs.hints.value;
    await tester.tap(find.byKey(const Key('setHints')));
    await tester.pump();
    expect(Prefs.hints.value, !hints);
    Prefs.hints.value = hints;
    await tester.tap(find.byKey(const Key('botSpeed-quick')));
    await tester.pump();
    expect(Prefs.botSpeed.value, 'quick');
    Prefs.botSpeed.value = 'normal';
    await tester.scrollUntilVisible(find.byKey(const Key('endMatch')), 200, scrollable: find.byType(Scrollable).last);
    expect(find.byKey(const Key('endMatch')), findsOneWidget);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byKey(const Key('chronicle')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('The Chronicle'), findsOneWidget);
    expect(find.textContaining('ROUND '), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test('chronicle lines are sorted into kinds', () {
    expect(ChronicleKind.of('Asha rolls 8.'), ChronicleKind.roll);
    expect(ChronicleKind.of('Asha gets 2 Wood.'), ChronicleKind.harvest);
    expect(ChronicleKind.of('Asha builds an Inn.'), ChronicleKind.build);
    expect(ChronicleKind.of('Ben declines Asha\'s offer.'), ChronicleKind.trade);
    expect(ChronicleKind.of('Asha plays a Bounty and takes 2 Wood.'), ChronicleKind.lore);
    expect(ChronicleKind.of('Asha moves the totem to the Forest 8.'), ChronicleKind.totem);
    expect(ChronicleKind.of('Warning: next round a Flood will cover the whole coast.'), ChronicleKind.warning);
    expect(ChronicleKind.of('The Flood strikes the whole coast.'), ChronicleKind.disaster);
    expect(ChronicleKind.of('Asha takes the Great Passage.'), ChronicleKind.award);
    expect(ChronicleKind.of('Asha wins with 10 points!'), ChronicleKind.finale);
  });
}
