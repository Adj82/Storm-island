import 'dart:math' as math;

import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/core/prefs.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/online_play.dart';
import 'package:stormbound_client/online/online_service.dart';
import 'package:stormbound_client/online/room.dart';
import 'package:stormbound_client/online/store.dart';

void main() {
  late MemoryRoomStore store;
  var clock = 1000000;

  OnlineService device(String uid) =>
      OnlineService(store.as(uid), clock: () => clock, random: math.Random(uid.hashCode));

  setUp(() {
    store = MemoryRoomStore();
    clock = 1000000;
  });

  Future<void> settle(WidgetTester tester, [int frames = 5]) async {
    for (var i = 0; i < frames; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('make a private room, friends join with the code, start, and moves arrive', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final me = device('me');
    Prefs.name.value = '';
    await tester.pumpWidget(
      MaterialApp(
        home: OnlinePlayScreen(go: OnlineGo.create, service: me),
      ),
    );
    await settle(tester);
    // No name yet: asked first, then the room is made straight away.
    await tester.enterText(find.byKey(const Key('nameField')), 'Asha');
    await tester.pump();
    await tester.tap(find.byKey(const Key('nameGo')));
    await settle(tester);

    final code = (tester.widget<SelectableText>(find.byKey(const Key('roomCode')))).data!;
    expect(looksLikeCode(code), isTrue);
    expect(find.text('Asha (you)'), findsOneWidget);

    await tester.runAsync(() async => device('ben').joinRoom(code.toLowerCase(), 'Ben'));
    await tester.runAsync(() async => device('cy').joinRoom(code, 'Cy'));
    await settle(tester);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.text('Cy'), findsOneWidget);

    await tester.tap(find.byKey(const Key('addBot')));
    await settle(tester);
    expect(find.text('Bot Coral'), findsOneWidget);
    await tester.tap(find.byKey(const Key('startMatch')));
    await settle(tester);

    // The table.
    expect(find.text('Setting up'), findsOneWidget);
    expect(find.byIcon(Icons.timer), findsOneWidget);
    final room = (await tester.runAsync(() async => store.transact(code, (r, _) => r!)))!;
    expect(room.status, RoomStatus.playing);

    // The last seats place first: the bot (tended by this device), then Cy on hers.
    Future<Game> now() async => ((await tester.runAsync(() async => store.transact(code, (r, _) => r!)))!).replay();
    for (var i = 0; i < 2; i++) {
      clock += 1000;
      expect(await tester.runAsync(() async => me.tend(code)), isTrue);
    }
    for (var i = 0; i < 2; i++) {
      final g = await now();
      expect(g.actor, 2);
      expect(await tester.runAsync(() async => device('cy').play(code, Bot(2).decide(g))), isNull);
    }
    // Ben (another device) moves next; this screen follows.
    final g = await now();
    expect(g.actor, 1);
    expect(await tester.runAsync(() async => device('ben').play(code, Bot(1).decide(g))), isNull);
    await settle(tester);
    expect(find.text('Ben is playing…'), findsOneWidget);

    // Leaving asks first, then a bot takes the seat.
    await tester.tap(find.byTooltip('Leave the match'));
    await settle(tester);
    expect(find.text('Leave the match?'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await settle(tester);
    final after = (await tester.runAsync(() async => store.transact(code, (r, _) => r!)))!;
    expect(after.seats[0].bot, isTrue);
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 1);
  });

  testWidgets('Quick Match alone: bots fill the table after a minute', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final me = device('solo');
    Prefs.name.value = 'Solo';
    await tester.pumpWidget(
      MaterialApp(
        home: OnlinePlayScreen(go: OnlineGo.quick, service: me),
      ),
    );
    await settle(tester);
    expect(find.textContaining('Looking for players'), findsOneWidget);
    clock += quickFillWithBots.inMilliseconds + 1000;
    await settle(tester, 8);
    expect(find.text('Setting up'), findsOneWidget);
    // Three bots joined.
    expect(find.byIcon(Icons.smart_toy), findsNWidgets(3));
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 1);
  });

  testWidgets('a wrong code says so', (tester) async {
    Prefs.name.value = 'X';
    await tester.pumpWidget(
      MaterialApp(
        home: OnlinePlayScreen(go: OnlineGo.join, code: 'ABCDEF', service: device('x')),
      ),
    );
    await settle(tester);
    expect(find.text('No room has that code.'), findsOneWidget);
  });
}
