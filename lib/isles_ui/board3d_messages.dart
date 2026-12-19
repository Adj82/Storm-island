/// The messages the game sends the 3D board (tools/art/board3d/viewer.html?embed=1), as plain
/// JSON-ready maps. Pure Dart, so they are tested without a browser (test/isles_ui/board3d_test.dart)
/// and a recorded match can be written out for the board's replay page (bin/board3d_replay.dart).
///
/// The game stays the only source of truth: it sends the whole visible state after every change
/// and the board redraws from it. Events only add animation on top, so a lost or late message can
/// never leave the board showing the wrong match (the rule board_fx.dart follows for the 2D board).
library;

import '../isles/isles.dart';
import 'board.dart' show BoardTargets;
import 'board_fx.dart';

/// Once, when the match screen opens: the island, its harbours, and the seed for the tiles'
/// cosmetic turns (so every player in an online match sees the same island).
Map<String, Object?> board3dInit(Game g) => {
  'seed': g.config.seed,
  'tiles': [
    for (final t in g.tiles.values) {'hex': t.hex.toJson(), 'terrain': t.terrain.name, 'number': t.number},
  ],
  'harbours': [
    for (final h in g.harbours) {'side': h.side.toJson(), 'resource': h.resource?.name},
  ],
};

/// After every change: everything on the board that a player can see.
Map<String, Object?> board3dState(Game g) {
  final next = g.next;
  return {
    'buildings': [
      for (final MapEntry(key: v, value: b) in g.buildings.entries)
        {'at': v.toJson(), 'owner': b.owner, 'home': b.home, 'guildhall': b.guildhall, 'warded': b.warded},
    ],
    'passages': [
      for (final MapEntry(key: e, value: p) in g.passages.entries) {'side': e.toJson(), 'owner': p},
    ],
    'ruins': [for (final v in g.ruins) v.toJson()],
    'totem': g.totem?.toJson(),
    // only the tiles not at normal output: 0 (cracked plaque, and the land flooded or under ash)
    // or 2 (glowing, and the land rich), with the disaster that did it
    'output': [
      for (final t in g.tiles.values)
        if (t.number != null && t.multiplier(g.round) != 1)
          {'hex': t.hex.toJson(), 'x': t.multiplier(g.round), 'cause': t.activeEffect(g.round)?.cause.name},
    ],
    'current': g.current,
    'next': next == null
        ? null
        : {
            'kind': next.kind.name,
            'tiles': [for (final h in g.nextTiles) h.toJson()],
            // where a Volcano will blow (its smoke shows already)
            'crater': next.crater?.toJson(),
            // tiles a Tide Turner will make Rich
            'turned': [for (final h in g.turned) h.toJson()],
          },
    // every harbour, those founded during the match (a Hidden Cove) after the island's own
    'harbours': [
      for (final h in g.harbours) {'side': h.side.toJson(), 'resource': h.resource?.name},
    ],
  };
}

/// What [player] may click now. The board sends each target back exactly as it was sent here.
Map<String, Object?> board3dTargets(BoardTargets t, int player) => {
  'player': player,
  'corners': [for (final v in t.corners) v.toJson()],
  'sides': [for (final e in t.sides) e.toJson()],
  'tiles': [
    for (final MapEntry(key: h, value: label) in t.tiles.entries) {'hex': h.toJson(), 'label': label},
  ],
};

/// What the Reckoning did to each building standing [before] it (game.dart _strike): a Ward
/// holds (and is spent), a Guildhall crumbles to an Inn, a Home Inn stands, any other Inn falls.
List<Map<String, Object?>> reckoningHits(BoardSnapshot before) => [
  for (final h in before.reckoningHits) {'at': h.at.toJson(), 'owner': h.owner, 'home': h.home, 'what': h.what},
];

/// The animations for going from [before] to [g]'s state, in order. The state message already
/// shows the result; these only add movement on top.
List<Map<String, Object?>> board3dEvents(BoardSnapshot before, Game g) {
  final out = <Map<String, Object?>>[];
  for (final MapEntry(key: v, value: b) in g.buildings.entries) {
    final was = before.buildings[v];
    if (was == null || (b.guildhall && !was.$2)) out.add({'kind': 'build', 'at': v.toJson(), 'owner': b.owner});
  }
  for (final MapEntry(key: e, value: p) in g.passages.entries) {
    if (!before.passages.containsKey(e)) out.add({'kind': 'build', 'side': e.toJson(), 'owner': p});
  }
  for (final v in before.buildings.keys) {
    if (!g.buildings.containsKey(v)) out.add({'kind': 'ruin', 'at': v.toJson()});
  }
  if (g.totem != before.totem && g.totem != null) out.add({'kind': 'totem', 'to': g.totem!.toJson()});
  final newRoll = g.rolled && (!before.rolled || before.turn != (g.round, g.current));
  if (g.dice case (final a, final b) when newRoll) out.add({'kind': 'roll', 'sum': a + b});
  // tiles a disaster has just struck: their effect changed
  final struck = <EventKind, List<Hex>>{};
  for (final t in g.tiles.values) {
    if (t.effect case final e? when !identical(e, before.effects[t.hex])) (struck[e.cause] ??= []).add(t.hex);
  }
  for (final MapEntry(key: cause, value: tiles) in struck.entries) {
    if (cause == EventKind.reckoning) continue;
    out.add({
      'kind': 'strike',
      'cause': cause.name,
      'tiles': [for (final h in tiles) h.toJson()],
    });
  }
  final last = g.lastEvent;
  if (last != null && !identical(last, before.last)) {
    if (last.kind == EventKind.reckoning) out.add({'kind': 'reckoning', 'hits': reckoningHits(before)});
    if (last.kind == EventKind.volcano && last.crater != null)
      out.add({'kind': 'eruption', 'crater': last.crater!.toJson()});
  }
  if (g.next != null && !identical(g.next, before.next)) out.add({'kind': 'announce', 'what': g.next!.kind.name});
  if (g.phase == Phase.play && before.turn.$2 != g.current && !newRoll) out.add({'kind': 'turn', 'player': g.current});
  return out;
}
