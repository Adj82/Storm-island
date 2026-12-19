import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/quick_chat.dart';
import 'package:stormbound_client/online/online_service.dart';
import 'package:stormbound_client/online/room.dart';
import 'package:stormbound_client/online/room_session.dart';
import 'package:stormbound_client/online/store.dart';

void main() {
  late MemoryRoomStore store;
  late int clock;
  var seq = 0;

  OnlineService device(String uid) =>
      OnlineService(store.as(uid), clock: () => clock, random: math.Random(1000 + seq++));

  Future<Room> roomOf(String code) => store.transact(code, (r, _) => r!);

  setUp(() {
    store = MemoryRoomStore();
    clock = 1_000_000;
  });

  /// Everyone at the table moves for themselves (with the bot's choices) until the match ends;
  /// any device tends the room for bot seats.
  Future<Game> playOut(String code, Map<String, OnlineService> people, {int maxMoves = 5000}) async {
    for (var n = 0; n < maxMoves; n++) {
      final room = await roomOf(code);
      if (room.status == RoomStatus.over) return room.replay();
      final g = room.replay();
      final seat = room.seats[g.actor];
      clock += 1000;
      if (seat.bot) {
        expect(await people.values.first.tend(code), isTrue);
      } else {
        expect(await people[seat.uid]!.play(code, Bot(g.actor).decide(g)), isNull);
      }
      for (final uid in people.keys) {
        await people[uid]!.heartbeat(code);
      }
    }
    fail('The match did not end.');
  }

  test('a private room: create, join by code, add a bot, start, play to the end', () async {
    final host = device('h');
    final ana = device('a');
    final ben = device('b');
    final code = await host.createPrivateRoom('Host');
    expect(looksLikeCode(code), isTrue);

    // Typed in lower case with a dash still works.
    final typed = '${code.substring(0, 3).toLowerCase()}-${code.substring(3)}';
    expect(await ana.joinRoom(typed, 'Ana'), code);
    expect(await ben.joinRoom(code, 'Host'), code); // the name is taken: becomes "Host 2"
    await expectLater(ana.addBot(code), throwsA(isA<RoomError>())); // only the host
    await host.addBot(code);

    var room = await roomOf(code);
    expect([for (final s in room.seats) s.name], ['Host', 'Ana', 'Host 2', 'Bot Coral']);
    expect(room.seats[3].bot, isTrue);

    await host.startRoom(code);
    room = await roomOf(code);
    expect(room.status, RoomStatus.playing);
    await expectLater(device('late').joinRoom(code, 'Late'), throwsA(isA<RoomError>()));

    final g = await playOut(code, {'h': host, 'a': ana, 'b': ben});
    expect(g.isOver, isTrue);
    room = await roomOf(code);
    expect(room.winner, g.winner);
    expect(room.movers.length, room.actions.length);
  });

  test('wrong codes, full rooms and moves for other seats are refused', () async {
    final host = device('h');
    await expectLater(host.joinRoom('NOPE', 'x'), throwsA(isA<RoomError>()));
    await expectLater(host.joinRoom('ZZZZZZ', 'x'), throwsA(isA<RoomError>()));
    final code = await host.createPrivateRoom('Host');
    for (final u in ['a', 'b', 'c']) {
      await device(u).joinRoom(code, u);
    }
    await expectLater(device('d').joinRoom(code, 'd'), throwsA(isA<RoomError>()));
    await host.startRoom(code);
    final g = (await roomOf(code)).replay();
    // The last seat (c) places first in setup; Ana cannot move for them.
    expect(g.actor, 3);
    final move = Bot(3).decide(g);
    expect(await device('a').play(code, move), isNotNull);
    expect(await device('c').play(code, move), isNull);
  });

  test('Quick Match puts four people at one table and starts at once', () async {
    final people = {
      for (final u in ['p1', 'p2', 'p3', 'p4']) u: device(u),
    };
    final codes = <String>{};
    for (final MapEntry(:key, :value) in people.entries) {
      codes.add(await value.quickMatch('Player $key'));
      clock += 2000;
    }
    expect(codes.length, 1);
    final code = codes.single;
    expect(await people['p1']!.tend(code), isTrue);
    final room = await roomOf(code);
    expect(room.status, RoomStatus.playing);
    expect(room.seats.where((s) => s.bot), isEmpty);
    expect(room.isPrivate, isFalse);
  });

  test('Quick Match: three people start after 45 s; one person gets bots after 60 s', () async {
    final a = device('a');
    final code = await a.quickMatch('A');
    await device('b').quickMatch('B');
    await device('c').quickMatch('C');
    for (final u in ['a', 'b', 'c']) {
      await device(u).heartbeat(code);
    }
    expect(await a.tend(code), isFalse);
    clock += quickStartWithThree.inMilliseconds;
    for (final u in ['a', 'b', 'c']) {
      clock += 1000;
      await device(u).heartbeat(code);
    }
    expect(await a.tend(code), isTrue);
    var room = await roomOf(code);
    expect(room.status, RoomStatus.playing);
    expect(room.seats.length, 3);

    // A fifth person finds no open room, so gets a new one, and bots after a minute.
    final solo = device('solo');
    final code2 = await solo.quickMatch('Solo');
    expect(code2, isNot(code));
    for (var i = 0; i < 6; i++) {
      clock += 10000;
      await solo.heartbeat(code2);
      await solo.tend(code2);
    }
    room = await roomOf(code2);
    expect(room.status, RoomStatus.playing);
    expect(room.seats.length, 4);
    expect(room.seats.where((s) => s.bot).length, 3);
  });

  test('a lobby frees the seats of people who left without saying so', () async {
    final a = device('a');
    final code = await a.quickMatch('A');
    await device('b').quickMatch('B');
    expect((await roomOf(code)).seats.length, 2);
    clock += lobbyStaleAfter.inMilliseconds + 5000;
    await a.heartbeat(code);
    expect(await a.tend(code), isTrue);
    expect([for (final s in (await roomOf(code)).seats) s.uid], ['a']);
  });

  test('when time runs out, a bot moves for the player; a player away 3 minutes is played by a bot', () async {
    final host = device('h');
    final ana = device('a');
    final code = await host.createPrivateRoom('Host');
    await host.addBot(code);
    await ana.joinRoom(code, 'Ana');
    await host.startRoom(code);

    // Ana sits last, so she places first; the host's device does nothing until her time is up.
    clock += 5000;
    await host.heartbeat(code);
    await ana.heartbeat(code);
    expect(await host.tend(code), isFalse);
    clock += turnTime.inMilliseconds;
    await ana.heartbeat(code);
    // The host (the first seat still here) tends the room: a bot places for Ana.
    expect(await host.tend(code), isTrue);
    var room = await roomOf(code);
    expect(room.actions.length, 1);
    expect(room.movers.single, 2);

    // Leaving mid-match hands the seat to a bot for good.
    await ana.leave(code);
    room = await roomOf(code);
    expect(room.seats[2].bot, isTrue);
    expect(room.seats[2].name, 'Ana');

    // The host vanishes: after 3 minutes nobody is fresh, so any device tends, and bots play on.
    clock += (awayAfter + const Duration(seconds: 5)).inMilliseconds;
    room = await roomOf(code);
    expect(room.isAway(0, clock), isTrue);
    expect(room.botPlays(0, clock), isTrue);
  });

  test('a room session follows the match move by move', () async {
    final host = device('h');
    final code = await host.createPrivateRoom('Host');
    await host.addBot(code);
    await host.addBot(code);
    final session = RoomSession(host, code, tick: const Duration(hours: 1))..start();
    await Future<void>.delayed(Duration.zero);
    expect(session.room!.status, RoomStatus.lobby);
    expect(session.isHost, isTrue);
    await host.startRoom(code);
    await Future<void>.delayed(Duration.zero);
    expect(session.game, isNotNull);
    expect(session.mySeat, 0);

    // The bots sit last, so they place first: tending plays them until it is the host's move.
    for (var i = 0; i < 4; i++) {
      clock += 1000;
      expect(await host.tend(code), isTrue);
      await Future<void>.delayed(Duration.zero);
    }
    expect(session.game!.history.length, 4);
    expect(session.game!.actor, 0);
    // The host places twice in a row (snake order), then a bot moves again.
    for (var i = 0; i < 4; i++) {
      expect(await session.play(Bot(0).decide(session.game!)), isNull);
      await Future<void>.delayed(Duration.zero);
    }
    expect(session.game!.history.length, 8);
    clock += 1000;
    expect(await host.tend(code), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(session.game!.history.length, 9);
    final fresh = (await roomOf(code)).replay();
    expect(session.game!.history.length, fresh.history.length);
    expect(session.game!.buildings.length, fresh.buildings.length);
    session.dispose();
  });

  test('only the host can end a running match, and nobody wins', () async {
    final host = device('h');
    final ana = device('a');
    final code = await host.createPrivateRoom('Host');
    await ana.joinRoom(code, 'Ana');
    await host.addBot(code);
    await host.startRoom(code);

    await expectLater(ana.endMatch(code), throwsA(isA<RoomError>()));
    expect((await roomOf(code)).status, RoomStatus.playing);

    await host.endMatch(code);
    final room = await roomOf(code);
    expect(room.status, RoomStatus.over);
    expect(room.winner, -1);
    expect(room.replay().isOver, isFalse);
    expect(await ana.play(code, Bot(0).decide(room.replay())), isNotNull); // no more moves
  });

  test('quick chat: each person sets only their own line, shown for a few seconds', () async {
    final host = device('h');
    final ana = device('a');
    final code = await host.createPrivateRoom('Host');
    await ana.joinRoom(code, 'Ana');
    await host.addBot(code);
    await ana.say(code, 'luck');
    expect((await roomOf(code)).say, isEmpty, reason: 'nothing is said in the lobby');
    await host.startRoom(code);
    await ana.say(code, 'luck');
    await host.say(code, 'e:thumbs');
    final room = await roomOf(code);
    expect(QuickChat.parse(room.say['a'])?.$1, 'luck');
    expect(QuickChat.parse(room.say['h'])?.$1, 'e:thumbs');
    expect(QuickChat.parse('nonsense@5'), isNull);
    expect(Room.fromMap(room.toMap()).say, room.say);
  });

  group('moves sent for someone else', () {
    late OnlineService host, ana;
    late String code;

    /// Sends [a] for its seat as [who], marked [kind], the way a modified app could.
    Future<void> send(String who, Action a, int kind, {int? at}) => store.transact(code, (r, write) {
      r!.actions.add(jsonEncode(a.toJson()));
      r.movers.add(a.player);
      r.at.add(at ?? clock);
      r.proxy.add(kind);
      write(r);
    });

    setUp(() async {
      host = device('h');
      ana = device('a');
      code = await host.createPrivateRoom('Host');
      await ana.joinRoom(code, 'Ana');
      await host.addBot(code); // seat 2, which places first
      await host.startRoom(code);
    });

    test('a bot seat only plays what the bot would', () async {
      final g = (await roomOf(code)).replay();
      expect(g.actor, 2);
      final botChoice = Bot(2).decide(g);
      final other = [
        for (final v in g.allVertices)
          if (PlaceInn(2, v).toJson().toString() != botChoice.toJson().toString() && g.validate(PlaceInn(2, v)) == null)
            PlaceInn(2, v),
      ].first;
      await send('a', other, botMove); // Ana places the bot's Inn where she likes
      expect((await roomOf(code)).replay().history, isEmpty);
      await send('a', botChoice, botMove);
      expect((await roomOf(code)).replay().history.length, 1);
    });

    test('a person\'s turn is only finished for them once their time is up', () async {
      // Bots place first; then it is Ana's turn (seat 1).
      for (var i = 0; i < 2; i++) {
        clock += 1000;
        expect(await host.tend(code), isTrue);
      }
      var room = await roomOf(code);
      var g = room.replay();
      expect(g.actor, 1);
      final finish = Bot(1).finish(g);
      await send('h', finish, timeoutMove); // the host plays Ana's move while she still has time
      room = await roomOf(code);
      expect(room.replay().history.length, 2);
      // A full bot move for her is refused too, until her time is up.
      await send('h', Bot(1).decide(g), botMove);
      expect((await roomOf(code)).replay().history.length, 2);
      clock += turnTime.inMilliseconds + 1000;
      await send('h', Bot(1).finish(g), timeoutMove);
      g = (await roomOf(code)).replay();
      expect(g.history.length, 3);
    });

    test('refused moves do not add time to a turn', () async {
      for (var i = 0; i < 2; i++) {
        clock += 1000;
        expect(await host.tend(code), isTrue);
      }
      var room = await roomOf(code);
      room.replay();
      final deadline = room.clock!.deadline;
      // Ana sends junk again and again; each write would have pushed the old timer on.
      for (var i = 0; i < 5; i++) {
        clock += 20000;
        await store.transact(code, (r, write) {
          r!.actions.add('junk');
          r.movers.add(1);
          r.at.add(clock);
          r.proxy.add(ownMove);
          r.deadline = clock + turnTime.inMilliseconds;
          write(r);
        });
      }
      room = await roomOf(code);
      room.replay();
      expect(room.clock!.deadline, deadline);
      // Her time is up, so the host's device finishes her turn.
      expect(await host.tend(code), isTrue);
      expect((await roomOf(code)).replay().history.length, 3);
    });
  });
}
