import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/core/prefs.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/table.dart';
import 'package:stormbound_client/isles_ui/table_screen.dart';
import 'package:stormbound_client/isles_ui/turn_sideways.dart';

void main() {
  setUp(() => Prefs.board3d.value = false);

  // a small phone, a common one, and a large one, each held sideways
  for (final size in const [Size(667, 375), Size(844, 390), Size(915, 412)]) {
    testWidgets('a match fits a phone held sideways at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // bots play every seat until it is the player's turn, after the roll
      final config = GameConfig(seed: 3, names: const ['P0', 'P1', 'P2', 'P3']);
      final probe = Game(config);
      final bots = <int, Bot>{};
      var moves = 0;
      while (moves < 40 || !(probe.actor == 0 && probe.rolled && !probe.placingTotem && probe.offer == null)) {
        probe.apply((bots[probe.actor] ??= Bot(probe.actor)).decide(probe));
        moves++;
      }
      await tester.pumpWidget(
        MaterialApp(
          home: TableScreen(
            config: config,
            seats: const [Seat.human, Seat.bot, Seat.bot, Seat.bot],
            autoplay: moves,
            save: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: 'nothing overflows');
      // every move is on screen, in the column down the right
      final end = tester.getRect(find.text('End turn'));
      final trade = tester.getRect(find.text('Trade'));
      expect(end.bottom, lessThanOrEqualTo(size.height));
      expect(trade.left, greaterThan(size.width * 0.7));
      expect(end.top, greaterThan(trade.top), reason: 'one under another');
      // every player's card down the left
      for (final name in ['P0', 'P1', 'P2', 'P3']) {
        expect(tester.getRect(find.text(name)).left, lessThan(size.width * 0.25));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a phone held upright is asked to turn sideways; a computer is not', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    Widget app() => const MaterialApp(home: TurnSideways(child: Scaffold(body: Text('the game'))));

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(app());
    expect(find.text('Turn your phone sideways'), findsOneWidget);

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpWidget(app());
    expect(find.text('Turn your phone sideways'), findsNothing);
    expect(find.text('the game'), findsOneWidget);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(app());
    expect(find.text('Turn your phone sideways'), findsNothing, reason: 'a narrow window on a computer');
    debugDefaultTargetPlatformOverride = null;
    await tester.pumpWidget(const SizedBox());
  });
}
