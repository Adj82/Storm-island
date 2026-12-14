// Records every room write the online code makes, for the Firestore rules test.
// Run from the repo root: dart run tools/firestore_rules_test/make_fixtures.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/online/online_service.dart';
import 'package:stormbound_client/online/room.dart';
import 'package:stormbound_client/online/store.dart';

var clock = 1000000000;
final out = <Map<String, Object?>>[];

class Rec extends MemoryRoomStore {
  Rec(this.base, String uid, this.label) : super(uid: uid);
  final MemoryRoomStore base;
  String Function() label;
  @override
  Stream<Room?> watch(String code) => base.watch(code);
  @override
  Future<List<Room>> openQuickRooms() => base.openQuickRooms();
  @override
  Future<T> transact<T>(String code, T Function(Room? room, void Function(Room room) write) body) =>
      base.transact(code, (room, write) {
        final before = room?.toMap();
        return body(room, (r) {
          out.add({'label': label(), 'uid': uid, 'code': code, 'now': clock, 'before': before, 'after': r.toMap()});
          write(r);
        });
      });
}

Future<void> main(List<String> args) async {
  final base = MemoryRoomStore();
  var step = 'x';
  OnlineService dev(String uid) =>
      OnlineService(Rec(base, uid, () => step), clock: () => clock, random: math.Random(uid.hashCode));
  Future<Room> room(String code) => base.transact(code, (r, _) => r!);

  final h = dev('host'), a = dev('ana'), b = dev('ben');
  step = 'create private';
  final code = await h.createPrivateRoom('Host');
  step = 'join private';
  await a.joinRoom(code, 'Ana');
  await b.joinRoom(code, 'Ben');
  step = 'lobby heartbeat';
  clock += 3000;
  await b.heartbeat(code);
  step = 'leave private lobby';
  await b.leave(code);
  step = 'rejoin private';
  await b.joinRoom(code, 'Ben');
  step = 'host adds bot';
  await h.addBot(code);
  step = 'host starts';
  await h.startRoom(code);
  final people = {'host': h, 'ana': a, 'ben': b};
  for (var n = 0; n < 60; n++) {
    final r = await room(code);
    final g = r.replay();
    clock += 1000;
    final s = r.seats[g.actor];
    if (s.bot) {
      step = 'bot move';
      await h.tend(code);
    } else {
      step = 'own move';
      await people[s.uid]!.play(code, Bot(g.actor).decide(g));
    }
  }
  step = 'quick chat';
  clock += 1000;
  await a.say(code, 'nice');
  await h.say(code, 'e:thumbs');
  await a.say(code, 'luck');
  step = 'match heartbeat';
  clock += 61000;
  await a.heartbeat(code);
  step = 'timeout move';
  clock += 95000;
  await a.heartbeat(code);
  await h.heartbeat(code);
  // whoever is up has timed out; the host tends
  await h.tend(code, botDelay: Duration.zero);
  step = 'leave match';
  await b.leave(code);

  // Quick match
  final q = [
    for (final u in ['q1', 'q2', 'q3']) dev(u),
  ];
  step = 'quick create';
  final qc = await q[0].quickMatch('Q1');
  step = 'quick join';
  await q[1].quickMatch('Q2');
  await q[2].quickMatch('Q3');
  step = 'quick start';
  clock += 46000;
  for (final d in q) {
    await d.heartbeat(qc);
  }
  await q[0].tend(qc);
  step = 'quick own move';
  final g = (await room(qc)).replay();
  await q[0].play(qc, Bot(0).decide(g));
  step = 'host ends match';
  clock += 1000;
  await q[0].endMatch(qc);

  // Lobby tidy in quick match: a stale seat dropped by another member
  step = 'quick create 2';
  final z = dev('z1');
  final zc = await z.quickMatch('Z1');
  step = 'quick join 2';
  await dev('z2').quickMatch('Z2');
  step = 'quick drop stale';
  clock += 40000;
  await z.heartbeat(zc);
  await z.tend(zc);

  File(args.isNotEmpty ? args.first : 'tools/firestore_rules_test/fixtures.json').writeAsStringSync(jsonEncode(out));
  stdout.writeln('${out.length} writes; private $code, quick $qc');
}
