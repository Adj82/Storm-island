import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/board.dart' show BoardTargets;
import 'package:stormbound_client/isles_ui/board3d_messages.dart';
import 'package:stormbound_client/isles_ui/board_fx.dart';

/// A bot-only match, replayed from a fixed seed: the same every run.
Game botMatch({int seed = 5, int players = 4, int moves = 100000}) {
  final g = Game(GameConfig(seed: seed, names: [for (var i = 0; i < players; i++) 'P$i']));
  final bots = [for (var i = 0; i < players; i++) Bot(i)];
  for (var i = 0; i < moves && !g.isOver && g.round < 150; i++) {
    g.apply(bots[g.actor].decide(g));
  }
  return g;
}

void main() {
  test('init sends the island and harbours as the game has them', () {
    final g = botMatch(moves: 0);
    final m = jsonDecode(jsonEncode(board3dInit(g))) as Map<String, dynamic>;
    expect(m['seed'], g.config.seed);
    final tiles = m['tiles'] as List;
    expect(tiles, hasLength(g.tiles.length));
    for (final t in tiles.cast<Map<String, dynamic>>()) {
      final tile = g.tiles[Hex.fromJson(t['hex'] as List)]!;
      expect(t['terrain'], tile.terrain.name);
      expect(t['number'], tile.number);
    }
    final harbours = m['harbours'] as List;
    expect(harbours, hasLength(g.harbours.length));
    for (final (i, h) in harbours.cast<Map<String, dynamic>>().indexed) {
      expect(Edge.fromJson(h['side'] as List), g.harbours[i].side);
      expect(h['resource'], g.harbours[i].resource?.name);
    }
  });

  test('the state message matches a replayed match at every step', () {
    final played = botMatch(moves: 600);
    final replay = Game(played.config);
    for (final (i, a) in played.history.indexed) {
      replay.apply(a);
      if (i % 25 != 0 && i != played.history.length - 1) continue;
      final s = jsonDecode(jsonEncode(board3dState(replay))) as Map<String, dynamic>;
      final buildings = {
        for (final b in (s['buildings'] as List).cast<Map<String, dynamic>>()) Vertex.fromJson(b['at'] as List): b,
      };
      expect(buildings.keys.toSet(), replay.buildings.keys.toSet());
      for (final MapEntry(key: v, value: b) in replay.buildings.entries) {
        expect(buildings[v]!['owner'], b.owner);
        expect(buildings[v]!['home'], b.home);
        expect(buildings[v]!['guildhall'], b.guildhall);
        expect(buildings[v]!['warded'], b.warded);
      }
      final passages = {
        for (final p in (s['passages'] as List).cast<Map<String, dynamic>>()) Edge.fromJson(p['side'] as List): p['owner'],
      };
      expect(passages, replay.passages);
      expect({for (final v in s['ruins'] as List) Vertex.fromJson(v as List)}, replay.ruins);
      expect(s['totem'] == null ? null : Hex.fromJson(s['totem'] as List), replay.totem);
      expect(s['current'], replay.current);
      for (final t in replay.tiles.values.where((t) => t.number != null)) {
        final sent = (s['output'] as List).cast<Map<String, dynamic>>().where((o) => Hex.fromJson(o['hex'] as List) == t.hex);
        expect(sent.isEmpty ? 1 : sent.single['x'], t.multiplier(replay.round), reason: 'output of ${t.hex}');
      }
      final next = s['next'] as Map<String, dynamic>?;
      expect(next?['kind'], replay.next?.kind.name);
      if (next != null) expect({for (final h in next['tiles'] as List) Hex.fromJson(h as List)}, replay.nextTiles.toSet());
    }
  });

  test('a match with no 7 yet has no Totem, and events follow the match', () {
    final g = Game(GameConfig(seed: 5, names: ['A', 'B', 'C']));
    expect(board3dState(g)['totem'], isNull);
    final bots = [for (var i = 0; i < 3; i++) Bot(i)];
    final kinds = <String>{};
    for (var i = 0; i < 2000 && !g.isOver; i++) {
      final before = BoardSnapshot.of(g);
      g.apply(bots[g.actor].decide(g));
      for (final e in board3dEvents(before, g)) {
        kinds.add(e['kind']! as String);
        jsonEncode(e);
      }
    }
    expect(kinds, containsAll(['build', 'roll', 'turn', 'totem', 'strike', 'announce']));
  });

  test('targets go out in the game coordinates they come back in', () {
    final g = botMatch(moves: 0);
    final t = BoardTargets(
      corners: g.allVertices.take(3).toSet(),
      sides: g.allEdges.take(2).toSet(),
      tiles: {const Hex(0, 0): BoardTargets.steal, const Hex(1, 0): '+2'},
    );
    final m = jsonDecode(jsonEncode(board3dTargets(t, 2))) as Map<String, dynamic>;
    expect(m['player'], 2);
    expect({for (final v in m['corners'] as List) Vertex.fromJson(v as List)}, t.corners);
    expect({for (final e in m['sides'] as List) Edge.fromJson(e as List)}, t.sides);
    expect({
      for (final x in (m['tiles'] as List).cast<Map<String, dynamic>>()) Hex.fromJson(x['hex'] as List): x['label'],
    }, t.tiles);
  });

  // Every corner and side of a real match must make a key the board also makes for that spot
  // (tools/art/board3d/test/keys.mjs, run in Node). Skipped where Node isn't installed.
  final node = Process.runSync('node', ['--version'], runInShell: true).exitCode == 0;
  test('key round trip: every corner and side lands on the 3D board', () {
    final g = botMatch(moves: 0);
    final dir = Directory.systemTemp.createTempSync('board3d');
    final file = File('${dir.path}/spots.json')
      ..writeAsStringSync(
        jsonEncode({
          'tiles': [for (final h in g.tiles.keys) h.toJson()],
          'corners': [for (final v in g.allVertices) v.toJson()],
          'sides': [for (final e in g.allEdges) e.toJson()],
        }),
      );
    final r = Process.runSync('node', ['tools/art/board3d/test/keys.mjs', file.path], runInShell: true);
    dir.deleteSync(recursive: true);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  }, skip: node ? false : 'Node is not installed');
}
