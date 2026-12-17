// Records a bot-only match as the messages the game sends the 3D board, for replay.html:
//
//   flutter test tools/art/board3d/make_replay_test.dart        (writes tools/art/out/board3d/replay.json)
//
// SEED=9 PLAYERS=3 pick another match. Each step is one action: the state after it, the events
// it set off, and what the next player to move may click (as the table would show them).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/board.dart' show BoardTargets;
import 'package:stormbound_client/isles_ui/board3d_messages.dart';
import 'package:stormbound_client/isles_ui/board_fx.dart';

/// What the player to move may click, as far as a bot's next move shows it.
BoardTargets targetsFor(Game g, Action next) {
  final p = g.actor;
  if (g.phase == Phase.setup) {
    final placed = g.setupInn;
    if (placed == null) return BoardTargets(corners: {for (final v in g.allVertices) if (g.spotFree(v)) v});
    return BoardTargets(sides: {for (final e in placed.edges) if (g.edgeOnIsland(e) && !g.passages.containsKey(e)) e});
  }
  if (g.placingTotem) {
    return BoardTargets(tiles: {
      for (final h in g.tiles.keys)
        if (h != g.totem) h: g.totemVictims(h, p).isEmpty ? '' : BoardTargets.steal,
    });
  }
  return switch (next) {
    BuildInn() => BoardTargets(corners: g.innSpots(p).toSet()),
    BuildPassage() => BoardTargets(sides: g.passageSpots(p).toSet()),
    BuildGuildhall() => BoardTargets(corners: {
      for (final e in g.buildings.entries)
        if (e.value.owner == p && !e.value.guildhall) e.key,
    }),
    _ => BoardTargets.none,
  };
}

void main() {
  test('record a match for the 3D board replay page', () {
    final seed = int.tryParse(Platform.environment['SEED'] ?? '') ?? 5;
    final players = int.tryParse(Platform.environment['PLAYERS'] ?? '') ?? 4;
    final g = Game(GameConfig(seed: seed, names: [for (var i = 0; i < players; i++) 'P${i + 1}']));
    final bots = [for (var i = 0; i < players; i++) Bot(i)];
    var next = bots[g.actor].decide(g);
    final steps = <Object?>[];
    final init = {...board3dInit(g), 'state': board3dState(g), 'targets': board3dTargets(targetsFor(g, next), g.actor)};
    while (!g.isOver && g.round < 150) {
      final before = BoardSnapshot.of(g);
      g.apply(next);
      final done = next;
      if (!g.isOver) next = bots[g.actor].decide(g);
      steps.add({
        'action': '${done.runtimeType} by P${done.player + 1}',
        'round': g.round,
        'state': board3dState(g),
        'events': board3dEvents(before, g),
        'targets': board3dTargets(g.isOver ? BoardTargets.none : targetsFor(g, next), g.actor),
      });
    }
    final out = File('tools/art/out/board3d/replay.json')..createSync(recursive: true);
    out.writeAsStringSync(jsonEncode({'init': init, 'steps': steps}));
    // ignore: avoid_print
    print('wrote ${steps.length} steps to ${out.path}');
  });
}
