import 'dart:convert';

import 'package:stormbound_client/isles/isles.dart';
import 'package:test/test.dart';

Game newGame({int players = 4, int seed = 1}) =>
    Game(GameConfig(seed: seed, names: [for (var i = 0; i < players; i++) 'P$i']));

/// Plays one bot move for whoever is to act.
void botStep(Game g, List<Bot> bots) => g.apply(bots[g.actor].decide(g));

/// A game with setup done by bots.
Game afterSetup({int players = 4, int seed = 1}) {
  final g = newGame(players: players, seed: seed);
  final bots = [for (var i = 0; i < players; i++) Bot(i)];
  while (g.phase == Phase.setup) {
    botStep(g, bots);
  }
  return g;
}

/// After a 7, lets everyone over the hand limit discard (as bots would).
void discardAll(Game g) {
  while (g.discarding.isNotEmpty) {
    g.apply(Bot(g.actor).decide(g));
  }
}

/// Everyone rolls (moving the totem like a bot on a 7) and ends their turn until [round] starts.
/// With [stay], the totem is kept where it stands (a 7 must move it, so the test puts it back).
void playToRound(Game g, int round, {bool stay = false}) {
  while (g.round < round) {
    g.apply(Roll(g.current));
    discardAll(g);
    if (g.placingTotem && stay && g.totem != null) {
      final keep = g.totem!;
      final other = g.tiles.keys.firstWhere((h) => h != keep);
      g.apply(PlaceTotem(g.current, other, from: g.totemVictims(other, g.current).firstOrNull));
      g.totem = keep;
    } else if (g.placingTotem) {
      g.apply(Bot(g.current).decide(g));
    }
    g.apply(EndTurn(g.current));
  }
}

/// Plays out the round (rolling and ending turns) until the game is decided.
void finishRound(Game g) {
  for (var i = 0; i < 40 && !g.isOver; i++) {
    if (!g.rolled) g.apply(Roll(g.current));
    discardAll(g);
    if (g.placingTotem) g.apply(Bot(g.current).decide(g));
    g.apply(EndTurn(g.current));
  }
}

/// Rolls for the current player until a 7 comes up (ending turns in between).
void rollUntilSeven(Game g) {
  for (;;) {
    g.apply(Roll(g.current));
    discardAll(g);
    if (g.placingTotem) return;
    g.apply(EndTurn(g.current));
  }
}

void main() {
  group('the island', () {
    test('19 land tiles, 54 building corners, 72 passage sides', () {
      final g = newGame();
      expect(g.tiles, hasLength(19));
      expect(g.allVertices, hasLength(54));
      expect(g.allEdges, hasLength(72));
      for (final e in g.allEdges) {
        expect(e.ends, hasLength(2));
      }
    });

    test('the right tiles and numbers; no 6 next to an 8', () {
      for (var seed = 1; seed <= 50; seed++) {
        final g = newGame(seed: seed);
        final counts = <Terrain, int>{};
        for (final t in g.tiles.values) {
          counts[t.terrain] = (counts[t.terrain] ?? 0) + 1;
          expect(t.number == null, t.terrain == Terrain.desert);
        }
        expect(counts, Rules.terrainCounts);
        final nums = [
          for (final t in g.tiles.values)
            if (t.number != null) t.number!,
        ]..sort();
        expect(nums, Rules.numbers);
        bool hot(Tile? t) => t?.number == 6 || t?.number == 8;
        for (final t in g.tiles.values.where(hot)) {
          expect(t.hex.neighbors.where((n) => hot(g.tiles[n])), isEmpty, reason: 'seed $seed');
        }
      }
    });

    test('the same seed makes the same island', () {
      String map(Game g) => [for (final t in g.tiles.values) '${t.hex}${t.terrain.name}${t.number}'].join();
      expect(map(newGame(seed: 9)), map(newGame(seed: 9)));
      expect(map(newGame(seed: 9)), isNot(map(newGame(seed: 10))));
    });
  });

  group('harbours', () {
    test('9 on the coast, spread out: 4 general, one special per resource', () {
      for (var seed = 1; seed <= 20; seed++) {
        final g = newGame(seed: seed);
        expect(g.coastSides, hasLength(30));
        expect(g.harbours, hasLength(9));
        expect(g.harbours.where((h) => h.resource == null), hasLength(Rules.generalHarbours));
        expect({for (final h in g.harbours) h.resource}.whereType<Resource>(), unorderedEquals(Resource.values));
        final corners = <Vertex>{};
        for (final h in g.harbours) {
          expect(g.tiles.containsKey(h.side.a) != g.tiles.containsKey(h.side.b), isTrue, reason: 'land meets sea');
          for (final v in h.side.ends) {
            expect(corners.add(v), isTrue, reason: 'harbours never share a corner');
          }
        }
      }
    });

    test('a building on a harbour corner improves the trade rate', () {
      final g = afterSetup();
      final p = g.current;
      g.apply(Roll(p));
      final general = g.harbours.firstWhere((h) => h.resource == null);
      final special = g.harbours.firstWhere((h) => h.resource == Resource.clay);
      g.buildings.removeWhere((v, b) => general.side.ends.contains(v) || special.side.ends.contains(v));
      g.buildings.removeWhere((v, b) => b.owner == p);
      expect(g.tradeRate(p, Resource.clay), Rules.bankRate);
      g.buildings[general.side.ends.first] = Building(p, home: false);
      expect(g.tradeRate(p, Resource.clay), 3);
      expect(g.tradeRate(p, Resource.wood), 3);
      g.buildings[special.side.ends.last] = Building(p, home: false);
      expect(g.tradeRate(p, Resource.clay), 2);
      expect(g.tradeRate(p, Resource.wood), 3);

      final hand = g.players[p].hand;
      hand
        ..subtract(hand.copy())
        ..add(Bag({Resource.clay: 2}));
      g.apply(BankTrade(p, Resource.clay, Resource.stone));
      expect(hand.toJson(), {'stone': 1});
    });
  });

  group('setup', () {
    test('snake order, the first Inn is the Home Inn, the second brings resources', () {
      final g = newGame(players: 3);
      // the last seat places first, so the first to play does not also get the best spot
      expect(g.setupOrder, [2, 1, 0, 0, 1, 2]);
      final bots = [for (var i = 0; i < 3; i++) Bot(i)];
      while (g.phase == Phase.setup) {
        botStep(g, bots);
      }
      expect(g.phase, Phase.play);
      expect(g.round, 1);
      for (var p = 0; p < 3; p++) {
        final mine = g.buildings.values.where((b) => b.owner == p).toList();
        expect(mine, hasLength(2));
        expect(mine.where((b) => b.home), hasLength(1));
        expect(g.passageCount(p), 2);
        expect(g.players[p].hand.total, greaterThan(0));
        expect(g.points(p), 2);
      }
    });

    test('Inns keep a corner apart, and the Passage must touch the new Inn', () {
      final g = newGame();
      final [a, b, c, ...] = g.setupOrder;
      final v = g.allVertices[20];
      g.apply(PlaceInn(a, v));
      final far = g.allEdges.firstWhere((e) => !v.edges.contains(e));
      expect(g.validate(PlacePassage(a, far)), contains('touch'));
      g.apply(PlacePassage(a, v.edges.firstWhere(g.edgeOnIsland)));
      expect(g.validate(PlaceInn(b, v.neighbors.first)), contains('free corner'));
      expect(g.validate(PlaceInn(c, v)), contains('not your move'));
    });
  });

  group('production and disasters', () {
    test('Inns get 1, Guildhalls 2, times the tile pattern', () {
      final g = afterSetup();
      final tile = g.tiles.values.firstWhere((t) => t.number == 6);
      final r = tile.terrain.resource!;
      g.buildings.clear();
      final corners = tile.hex.corners;
      g.buildings[corners[0]] = Building(0, home: true);
      g.buildings[corners[3]] = Building(1, home: true)..guildhall = true;
      final others = g.tiles.values.where((t) => t.number == 6 && t != tile);
      for (final t in others) {
        t.effect = null;
      }
      expect(g.production(6)[0][r], 1);
      expect(g.production(6)[1][r], 2);

      tile.effect = TileEffect(EventKind.flood, Pattern.rich, g.round);
      expect(g.production(6)[1][r], 4, reason: 'a Guildhall on a Rich tile');
      tile.effect = TileEffect(EventKind.flood, Pattern.shaken, g.round);
      expect(g.production(6)[1][r], 0);
      expect(g.production(7).every((b) => b.isEmpty), isTrue);
    });

    test('patterns last 5 rounds', () {
      final t = Tile(Hex.origin, Terrain.fields, 5)..effect = const TileEffect(EventKind.volcano, Pattern.reborn, 10);
      expect([for (var r = 9; r <= 15; r++) t.multiplier(r)], [1, 0, 0, 2, 2, 1, 1]);
      expect(Pattern.rich.boxes, [2, 2, 1, 1, 1]);
      expect(Pattern.shaken.boxes, [0, 0, 1, 1, 1]);
    });

    test('warned in round 4, strikes in round 5, then every 5 rounds; the first is never the Reckoning', () {
      for (var seed = 1; seed <= 30; seed++) {
        final g = afterSetup(seed: seed);
        playToRound(g, 3);
        expect(g.next, isNull);
        playToRound(g, 4);
        expect(g.next?.round, 5);
        expect(g.next?.kind, isNot(EventKind.reckoning));
        playToRound(g, 5);
        expect(g.next, isNull);
        expect(g.lastEvent?.round, 5);
        playToRound(g, 9);
        expect(g.next?.round, 10);
      }
    });

    test('a Flood hits the 12 coast tiles; a Volcano its crater and the tiles around it', () {
      expect(Rules.floodTiles(), hasLength(12));
      expect(Rules.floodTiles().every((h) => h.ring == 2), isTrue);
      expect(Rules.volcanoTiles(Hex.origin), hasLength(7));
      expect(Rules.volcanoTiles(const Hex(2, 0)), hasLength(4), reason: 'the sea takes the rest');
      const volcano = Announcement(EventKind.volcano, 5, crater: Hex.origin);
      expect(volcano.tilesWith(null), hasLength(7));

      final g = afterSetup();
      playToRound(g, 4);
      g.totem = Rules.floodTiles().first; // inside the flood: adds nothing
      g.next = const Announcement(EventKind.flood, 5);
      playToRound(g, 5, stay: true);
      for (final t in g.tiles.values) {
        final hit = t.activeEffect(5);
        if (t.terrain == Terrain.desert || t.hex.ring < 2) {
          expect(hit, isNull);
        } else {
          expect(hit?.pattern, Rules.effects[EventKind.flood]![t.terrain.resource]);
        }
      }
    });

    for (final kind in [EventKind.flood, EventKind.volcano]) {
      test('a ${kind.label} strikes its usual tiles plus the tile the totem stands on when it strikes', () {
        final g = afterSetup();
        playToRound(g, 4);
        // A Volcano on the far coast; the totem first on a tile it would hit anyway, then moved inland.
        const crater = Hex(2, 0);
        g.next = Announcement(kind, 5, crater: crater);
        final usual = g.next!.tiles;
        final inside = usual.first;
        final outside = g.tiles.values.firstWhere((t) => t.terrain.resource != null && !usual.contains(t.hex)).hex;
        g.totem = inside;
        expect(g.nextTiles, unorderedEquals(usual), reason: 'nothing extra when the totem is inside the area');
        g.totem = outside; // moved by a 7 during the warning round
        expect(g.nextTiles, unorderedEquals([...usual, outside]));
        for (final t in g.tiles.values) {
          t.effect = null;
        }
        playToRound(g, 5, stay: true);
        final hit = [
          for (final t in g.tiles.values)
            if (t.activeEffect(5) != null) t.hex,
        ];
        expect(
          hit,
          unorderedEquals([
            for (final h in [...usual, outside])
              if (g.tiles[h]!.terrain.resource != null) h,
          ]),
        );
        expect(g.tiles[outside]!.effect!.pattern, Rules.effects[kind]![g.tiles[outside]!.terrain.resource]);
        expect(g.lastTotem, outside);
      });
    }

    test('Reckoning: Guildhalls drop to Inns, other Inns fall, Home Inns and Passages stay', () {
      final g = afterSetup();
      playToRound(g, 4);
      final passages = Map.of(g.passages);
      final p0 = [
        for (final e in g.buildings.entries)
          if (e.value.owner == 0) e,
      ];
      final home = p0.firstWhere((e) => e.value.home).key;
      final other = p0.firstWhere((e) => !e.value.home).key;
      g.buildings[home]!.guildhall = true;
      final p1Second = g.buildings.entries.firstWhere((e) => e.value.owner == 1 && !e.value.home).key;
      g.buildings[p1Second]!.guildhall = true;
      g.next = const Announcement(EventKind.reckoning, 5);
      playToRound(g, 5);
      expect(g.buildings[home]?.guildhall, isFalse, reason: 'a Home Guildhall drops to an Inn');
      expect(g.buildings[other], isNull, reason: 'a plain Inn is destroyed');
      expect(g.buildings[p1Second]?.guildhall, isFalse, reason: 'a Guildhall survives as an Inn');
      expect(g.points(2), 1, reason: 'only the Home Inn is left');
      expect(g.passages, passages);
      expect(g.hadReckoning, isTrue);
    });

    test('the Reckoning grows likelier until it strikes', () {
      int c(int since, bool had) => Rules.reckoningChance(eventsSinceReckoning: since, hadReckoning: had);
      expect([c(0, false), c(1, false), c(2, false), c(3, false), c(4, false), c(9, false)], [0, 40, 80, 80, 80, 80]);
      expect([c(0, true), c(1, true), c(2, true)], [5, 40, 80]);
    });
  });

  group('the totem', () {
    test('a 7 makes the roller move the totem before anything else; no totem before the first 7', () {
      final g = afterSetup();
      expect(g.totem, isNull);
      rollUntilSeven(g);
      final p = g.current;
      expect(g.validate(EndTurn(p)), contains('totem'));
      expect(g.validate(BankTrade(p, Resource.wood, Resource.clay)), contains('totem'));
      expect(g.validate(PlaceTotem(p, const Hex(3, 0))), contains('land'));
      final empty = g.tiles.keys.firstWhere((h) => h.corners.every((v) => g.buildings[v] == null));
      g.apply(PlaceTotem(p, empty));
      expect(g.totem, empty);
      expect(g.placingTotem, isFalse);
      expect(g.validate(PlaceTotem(p, empty)), contains('only on a 7'));
      g.apply(EndTurn(p));
    });

    test('the roller takes 1 resource from a rival they pick on that tile; never from themselves', () {
      final g = afterSetup();
      rollUntilSeven(g);
      final p = g.current, q = (p + 1) % 4, r = (p + 2) % 4;
      final tile = g.tiles.values.firstWhere((t) => t.terrain.resource != null).hex;
      g.buildings.clear();
      final c = tile.corners;
      g.buildings[c[0]] = Building(q, home: true);
      g.buildings[c[2]] = Building(r, home: true);
      g.buildings[c[4]] = Building(p, home: true);
      for (final pl in g.players) {
        pl.hand.subtract(pl.hand.copy());
      }
      g.players[q].hand.add(Bag({Resource.stone: 2}));
      g.players[r].hand.add(Bag({Resource.fish: 1}));
      expect(g.totemVictims(tile, p), unorderedEquals([q, r]));
      expect(g.validate(PlaceTotem(p, tile)), contains('Pick'));
      expect(g.validate(PlaceTotem(p, tile, from: p)), isNotNull);
      g.apply(PlaceTotem(p, tile, from: q));
      expect(g.players[q].hand.toJson(), {'stone': 1});
      expect(g.players[p].hand.toJson(), {'stone': 1});
      expect(g.players[r].hand.total, 1);
    });

    test('a rival with an empty hand cannot be picked; with nobody to rob the totem still moves', () {
      final g = afterSetup();
      rollUntilSeven(g);
      final p = g.current, q = (p + 1) % 4;
      final tile = g.tiles.keys.first;
      g.buildings
        ..clear()
        ..[tile.corners[0]] = Building(q, home: true);
      g.players[q].hand.subtract(g.players[q].hand.copy());
      expect(g.totemVictims(tile, p), isEmpty);
      expect(g.validate(PlaceTotem(p, tile, from: q)), isNotNull);
      g.apply(PlaceTotem(p, tile));
      expect(g.totem, tile);
    });

    test('the totem never stops a tile producing', () {
      final g = afterSetup();
      final tile = g.tiles.values.firstWhere((t) => t.number == 8);
      for (final t in g.tiles.values) {
        t.effect = null;
      }
      final before = g.production(8);
      g.totem = tile.hex;
      expect([for (final b in g.production(8)) b.toJson()], [for (final b in before) b.toJson()]);
    });

    test('a bot adds a rival tile to a known Volcano, not its own, and robs when it can', () {
      final g = afterSetup();
      rollUntilSeven(g);
      final p = g.current, q = (p + 1) % 4;
      g.buildings.clear();
      // A Volcano on the far coast; clay pits elsewhere would be shaken if the totem pulls it there.
      const crater = Hex(2, 0);
      final away = Rules.volcanoTiles(crater);
      final clay = g.tiles.values.where((t) => t.terrain == Terrain.clayPit && !away.contains(t.hex)).toList();
      expect(clay.length, greaterThanOrEqualTo(2), reason: 'island 1 has two clay pits clear of the crater');
      final mine = clay[0].hex.corners.first,
          theirs = clay[1].hex.corners.firstWhere((v) => !v.hexes.contains(clay[0].hex));
      g.buildings[mine] = Building(p, home: true);
      g.buildings[theirs] = Building(q, home: true)..guildhall = true;
      g.players[q].hand.add(Bag({Resource.wood: 1}));
      g.next = Announcement(EventKind.volcano, g.round + 1, crater: crater);
      final a = Bot(p).decide(g) as PlaceTotem;
      expect(theirs.hexes, contains(a.tile), reason: 'a tile under the rival Guildhall');
      expect(mine.hexes, isNot(contains(a.tile)), reason: 'not the bot\'s own');
      expect(a.from, q);
      expect(g.validate(a), isNull);
    });
  });

  group('a turn', () {
    test('roll first; Expeditions once per Guildhall, bringing what the tile makes this round', () {
      final g = afterSetup();
      final p = g.current;
      final at = g.buildings.entries.firstWhere((e) => e.value.owner == p).key;
      final tile = at.hexes.firstWhere((h) => g.tiles[h]?.terrain.resource != null);
      expect(g.validate(Expedition(p, at, tile)), contains('Roll'));
      g.apply(Roll(p));
      expect(g.validate(Expedition(p, at, tile)), contains('Guildhalls'));
      g.buildings[at]!.guildhall = true;
      final before = g.players[p].hand.total;
      g.apply(Expedition(p, at, tile));
      expect(g.players[p].hand.total, before + 1);
      expect(g.validate(Expedition(p, at, tile)), contains('already'));

      // A stopped tile gives nothing, a rich one double.
      for (final (pattern, gain) in [(Pattern.shaken, 0), (Pattern.rich, 2)]) {
        g.expeditionsUsed.clear();
        g.tiles[tile]!.effect = TileEffect(EventKind.flood, pattern, g.round);
        final had = g.players[p].hand.total;
        g.apply(Expedition(p, at, tile));
        expect(g.players[p].hand.total, had + gain, reason: pattern.label);
      }
    });

    test('building: costs, connection, the corner rule, rival buildings block Passages, and the win', () {
      final g = afterSetup();
      final p = g.current;
      g.apply(Roll(p));
      final hand = g.players[p].hand;
      hand.subtract(hand.copy());
      final spot = g.passageSpots(p).first;
      expect(g.validate(BuildPassage(p, spot)), contains('need'));
      hand.add(Rules.cost(BuildKind.passage));
      g.apply(BuildPassage(p, spot));
      expect(hand.isEmpty, isTrue);
      final unconnected = g.allEdges.firstWhere((e) => !g.passages.containsKey(e) && !g.passageConnects(e, p));
      hand.add(Rules.cost(BuildKind.passage));
      expect(g.validate(BuildPassage(p, unconnected)), contains('connect'));

      // A rival building on a corner stops a Passage passing through it.
      final rival = (p + 1) % 4;
      final rivalAt = g.buildings.entries.firstWhere((e) => e.value.owner == rival).key;
      final through = rivalAt.edges.firstWhere((e) => g.edgeOnIsland(e) && !g.passages.containsKey(e));
      g.passages[rivalAt.edges.firstWhere((e) => e != through)] = p; // pretend p reached it
      expect(g.passageConnects(through, p), isFalse);

      hand.add(Rules.cost(BuildKind.guildhall));
      final mine = g.buildings.entries.firstWhere((e) => e.value.owner == p).key;
      g.apply(BuildGuildhall(p, mine));
      expect(g.points(p), 3);
      expect(g.validate(BuildGuildhall(p, mine)), contains('upgrade'));

      // Reaching the target starts the final round; the win comes when the round is over.
      while (g.points(p) < Rules.targetPoints - 1) {
        g.buildings[g.allVertices.firstWhere((v) => g.spotFree(v))] = Building(p, home: false);
      }
      hand.add(Rules.cost(BuildKind.guildhall));
      g.apply(BuildGuildhall(p, g.buildings.entries.firstWhere((e) => e.value.owner == p && !e.value.guildhall).key));
      expect(g.finalRound, isTrue);
      expect(g.reached, [p]);
      expect(g.isOver, isFalse, reason: 'everyone gets the same number of turns');
      finishRound(g);
      expect(g.winner, p);
      expect(g.isOver, isTrue);
    });

    test('trading: the bank takes 4 for 1; offers are accepted, declined or withdrawn', () {
      final g = afterSetup();
      final p = g.current, q = (p + 1) % 4;
      g.apply(Roll(p));
      g.harbours.clear();
      final mine = g.players[p].hand, theirs = g.players[q].hand;
      mine
        ..subtract(mine.copy())
        ..add(Bag({Resource.wood: 4}));
      g.apply(BankTrade(p, Resource.wood, Resource.stone));
      expect(mine.toJson(), {'stone': 1});

      theirs
        ..subtract(theirs.copy())
        ..add(Bag({Resource.fish: 2}));
      g.apply(OfferTrade(p, q, Bag({Resource.stone: 1}), Bag({Resource.fish: 2})));
      expect(g.actor, q);
      expect(g.validate(EndTurn(p)), contains('Waiting'));
      g.apply(AnswerOffer(q, accept: true));
      expect(mine.toJson(), {'fish': 2});
      expect(theirs.toJson(), {'stone': 1});

      g.apply(OfferTrade(p, q, Bag({Resource.fish: 1}), Bag({Resource.stone: 1})));
      g.apply(AnswerOffer(q, accept: false));
      expect(mine.toJson(), {'fish': 2});
      g.apply(OfferTrade(p, q, Bag({Resource.fish: 1}), Bag()));
      g.apply(CancelOffer(p));
      expect(g.offer, isNull);
    });

    test('counter-offers: sent back changed, back and forth, up to 3 per trade', () {
      final g = afterSetup();
      final p = g.current, q = (p + 1) % 4;
      g.apply(Roll(p));
      final mine = g.players[p].hand, theirs = g.players[q].hand;
      mine
        ..subtract(mine.copy())
        ..add(Bag({Resource.wood: 3}));
      theirs
        ..subtract(theirs.copy())
        ..add(Bag({Resource.fish: 3}));
      expect(g.validate(CounterOffer(p, Bag(), Bag({Resource.wood: 1}))), contains('no offer'));

      g.apply(OfferTrade(p, q, Bag({Resource.wood: 1}), Bag({Resource.fish: 2})));
      // only the player answering can counter, and only with what they hold
      expect(g.validate(CounterOffer(p, Bag({Resource.wood: 1}), Bag())), isNotNull);
      expect(g.validate(CounterOffer(q, Bag({Resource.fish: 4}), Bag())), contains('do not have'));
      expect(g.validate(CounterOffer(q, Bag(), Bag())), contains('needs something'));

      g.apply(CounterOffer(q, Bag({Resource.fish: 1}), Bag({Resource.wood: 1})));
      expect(g.offer!.from, q);
      expect(g.offer!.to, p);
      expect(g.actor, p);
      expect(g.validate(EndTurn(p)), contains('Answer'));
      g.apply(CounterOffer(p, Bag({Resource.wood: 2}), Bag({Resource.fish: 3})));
      g.apply(CounterOffer(q, Bag({Resource.fish: 2}), Bag({Resource.wood: 2})));
      expect(g.offer!.counters, 3);
      expect(g.validate(CounterOffer(p, Bag({Resource.wood: 1}), Bag({Resource.fish: 2}))), contains('No more'));
      g.apply(AnswerOffer(p, accept: true));
      expect(g.offer, isNull);
      expect(mine.toJson(), {'wood': 1, 'fish': 2});
      expect(theirs.toJson(), {'wood': 2, 'fish': 1});
      expect(g.actor, p);

      // declining a counter ends the trade; a new offer starts the count again
      g.apply(OfferTrade(p, q, Bag({Resource.wood: 1}), Bag({Resource.fish: 1})));
      g.apply(CounterOffer(q, Bag({Resource.fish: 1}), Bag({Resource.wood: 1})));
      g.apply(AnswerOffer(p, accept: false));
      expect(g.offer, isNull);
      g.apply(OfferTrade(p, q, Bag({Resource.wood: 1}), Bag({Resource.fish: 1})));
      expect(g.offer!.counters, 0);

      final json = CounterOffer(q, Bag({Resource.fish: 1}), Bag({Resource.wood: 2})).toJson();
      final back = Action.fromJson(json) as CounterOffer;
      expect(
        [back.player, back.give.toJson(), back.get.toJson()],
        [
          q,
          {'fish': 1},
          {'wood': 2},
        ],
      );
    });
  });

  group('lore cards and awards', () {
    /// A game after setup where the current player has rolled, with an empty hand.
    (Game, int) rolled() {
      final g = afterSetup(seed: 5);
      final p = g.current;
      g.apply(Roll(p));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(p).decide(g));
      final hand = g.players[p].hand;
      hand.subtract(hand.copy());
      return (g, p);
    }

    test('costs follow Catan: settlement 4 different, city 3 stone + 2 wheat, card stone + fish + wheat', () {
      expect(Rules.cost(BuildKind.passage).toJson(), {'wood': 1, 'clay': 1});
      expect(Rules.cost(BuildKind.inn).toJson(), {'wheat': 1, 'wood': 1, 'fish': 1, 'clay': 1});
      expect(Rules.cost(BuildKind.guildhall).toJson(), {'wheat': 2, 'stone': 3});
      expect(Rules.cardCost.toJson(), {'wheat': 1, 'stone': 1, 'fish': 1});
    });

    test('the deck: 34 cards, more Storm Wards than Totem Calls, shuffled by the seed', () {
      final g = newGame();
      expect(g.deck, hasLength(34));
      expect(
        g.deck.where((c) => c == DevCard.ward).length,
        greaterThan(g.deck.where((c) => c == DevCard.totem).length),
      );
      expect(newGame().deck, g.deck);
      expect(newGame(seed: 2).deck, isNot(g.deck));
    });

    test('buying draws the top card; it cannot be played the same turn; one card a turn', () {
      final (g, p) = rolled();
      final me = g.players[p];
      expect(g.validate(BuyCard(p)), contains('need'));
      g.deck
        ..add(DevCard.bounty)
        ..add(DevCard.bounty);
      me.hand.add(Rules.cardCost);
      g.apply(BuyCard(p));
      expect(me.cards, [DevCard.bounty]);
      expect(me.hand.isEmpty, isTrue);
      expect(g.validate(PlayCard(p, DevCard.bounty, picks: [Resource.wood, Resource.clay])), contains('next turn'));
      g.apply(EndTurn(p));
      playToRound(g, g.round + 1);
      while (g.current != p) {
        g.apply(Roll(g.current));
        discardAll(g);
        if (g.placingTotem) g.apply(Bot(g.current).decide(g));
        g.apply(EndTurn(g.current));
      }
      g.apply(Roll(p));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(p).decide(g));
      final before = me.hand.copy();
      expect(g.validate(PlayCard(p, DevCard.bounty, picks: [Resource.wood])), contains('Pick 2'));
      g.apply(PlayCard(p, DevCard.bounty, picks: [Resource.wood, Resource.clay]));
      expect(me.hand[Resource.wood], before[Resource.wood] + 1);
      expect(me.hand[Resource.clay], before[Resource.clay] + 1);
      me.cards.add(DevCard.tribute);
      expect(g.validate(PlayCard(p, DevCard.tribute, picks: [Resource.wood])), contains('one lore card'));
    });

    test('a Totem Call can be played before rolling and moves the totem', () {
      final g = afterSetup(seed: 5);
      final p = g.current;
      g.players[p].cards.add(DevCard.totem);
      g.apply(PlayCard(p, DevCard.totem));
      expect(g.placingTotem, isTrue);
      expect(g.validate(Roll(p)), contains('totem'));
      g.apply(Bot(p).decide(g));
      expect(g.placingTotem, isFalse);
      expect(g.rolled, isFalse);
      expect(g.validate(Roll(p)), isNull);
      expect(g.players[p].played[DevCard.totem], 1);
    });

    test('a Tribute takes all of one resource from every rival; Masons build 2 free Passages', () {
      final (g, p) = rolled();
      for (var i = 0; i < g.playerCount; i++) {
        if (i != p) g.players[i].hand[Resource.fish] = 2;
      }
      g.players[p].cards.addAll([DevCard.tribute, DevCard.masons]);
      g.apply(PlayCard(p, DevCard.tribute, picks: [Resource.fish]));
      expect(g.players[p].hand[Resource.fish], 2 * (g.playerCount - 1));
      for (var i = 0; i < g.playerCount; i++) {
        if (i != p) expect(g.players[i].hand[Resource.fish], 0);
      }
      g.cardPlayed = false; // as on a later turn
      g.apply(PlayCard(p, DevCard.masons));
      expect(g.freePassages, 2);
      g.apply(BuildPassage(p, g.passageSpots(p).first));
      g.apply(BuildPassage(p, g.passageSpots(p).first));
      expect(g.freePassages, 0);
      expect(g.validate(BuildPassage(p, g.passageSpots(p).first)), contains('need'));
    });

    test('a Storm Ward keeps one building whole through the Reckoning, once', () {
      final g = afterSetup();
      playToRound(g, 4);
      g.apply(Roll(0));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(0).decide(g));
      final second = g.buildings.entries.firstWhere((e) => e.value.owner == 0 && !e.value.home).key;
      final home = g.buildings.entries.firstWhere((e) => e.value.owner == 0 && e.value.home).key;
      g.buildings[second]!.guildhall = true;
      g.players[0].cards.addAll([DevCard.ward, DevCard.ward]);
      expect(g.validate(PlayCard(0, DevCard.ward, at: home)), contains('Home'));
      g.apply(PlayCard(0, DevCard.ward, at: second));
      expect(g.buildings[second]!.warded, isTrue);
      expect(g.players[0].cards, [DevCard.ward]);
      g.apply(EndTurn(0));
      g.next = const Announcement(EventKind.reckoning, 5);
      playToRound(g, 5);
      expect(g.hadReckoning, isTrue);
      expect(g.buildings[second]?.guildhall, isTrue, reason: 'the guarded Guildhall stands as it was');
      expect(g.buildings[second]!.warded, isFalse, reason: 'the Ward is spent');
      expect(g.log.any((l) => l.contains('guarded building')), isTrue);
    });

    test('a Storm Ward guards a Home raised to a Guildhall (a Home Inn needs none)', () {
      final g = afterSetup();
      playToRound(g, 4);
      g.apply(Roll(0));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(0).decide(g));
      final home = g.buildings.entries.firstWhere((e) => e.value.owner == 0 && e.value.home).key;
      g.players[0].cards.add(DevCard.ward);
      expect(g.validate(PlayCard(0, DevCard.ward, at: home)), contains('Home Inn'));
      g.buildings[home]!.guildhall = true;
      expect(g.validate(PlayCard(0, DevCard.ward, at: home)), isNull);
      g.apply(PlayCard(0, DevCard.ward, at: home));
      g.apply(EndTurn(0));
      g.next = const Announcement(EventKind.reckoning, 5);
      playToRound(g, 5);
      expect(g.buildings[home]!.guildhall, isTrue, reason: 'the guarded Home Guildhall does not crumble');
    });

    test('the Great Passage: 5 in a line, a rival building cuts it, the holder keeps a tie', () {
      final g = afterSetup(players: 3);
      final p = g.current;
      g.passages.clear();
      // A straight walk of 6 passages around the centre tile.
      final ring = Hex.origin.sides;
      final path = [for (final v in Hex.origin.corners) v];
      expect(path, hasLength(6));
      g.buildings.removeWhere((v, b) => path.contains(v) || ring.any((e) => e.ends.contains(v)));
      for (var i = 0; i < 5; i++) {
        final e = path[i].edges.firstWhere((e) => e.ends.contains(path[i + 1]));
        g.passages[e] = p;
      }
      expect(g.longestPassage(p), 5);
      g.apply(Roll(p));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(p).decide(g));
      expect(g.awards[Award.passage], p);
      expect(g.publicPoints(p), g.inns(p) + 2 * g.guildhalls(p) + Rules.awardPoints);
      // A rival building in the middle cuts the line into 2 and 3.
      g.buildings[path[2]] = Building((p + 1) % 3, home: false);
      expect(g.longestPassage(p), 3);
      g.apply(EndTurn(p));
      expect(g.awards[Award.passage], isNull);
    });

    test('the Island Warden: 3 Storm and Spirit cards played', () {
      final g = afterSetup(players: 3);
      final p = g.current;
      g.players[p].played[DevCard.totem] = 2;
      g.players[p].played[DevCard.ward] = 1;
      g.players[p].played[DevCard.bounty] = 3; // a Sea card: not counted
      g.apply(Roll(p));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(p).decide(g));
      expect(g.awards[Award.warden], p);
      final q = (p + 1) % 3;
      g.players[q].played[DevCard.earthshaker] = 1;
      g.players[q].played[DevCard.totem] = 2;
      g.apply(EndTurn(p));
      expect(g.awards[Award.warden], p, reason: 'a tie leaves it with the holder');
      g.players[q].played[DevCard.ward] = 1;
      g.apply(Roll(q));
      expect(g.awards[Award.warden], q);
    });

    /// A game in round 4 (a warning round) where player 0 has rolled, with [next] announced.
    Game warned(Announcement Function(Game) next) {
      final g = afterSetup();
      playToRound(g, 4);
      g.apply(Roll(0));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(0).decide(g));
      g.next = next(g);
      return g;
    }

    test('Storm cards wait for a warning: Earthshaker only for a Volcano', () {
      final (g, p) = rolled();
      g.players[p].cards.addAll([DevCard.earthshaker, DevCard.tideTurner, DevCard.stormHarvest]);
      for (final c in [DevCard.earthshaker, DevCard.tideTurner, DevCard.stormHarvest]) {
        expect(g.validate(PlayCard(p, c), anyTarget: true), contains('announced'));
      }
      g.next = Announcement(EventKind.flood, g.round + 1);
      expect(g.validate(PlayCard(p, DevCard.earthshaker), anyTarget: true), contains('Volcano'));
      expect(g.validate(PlayCard(p, DevCard.tideTurner), anyTarget: true), isNull);
      expect(g.validate(PlayCard(p, DevCard.stormHarvest)), isNull);
      g.next = Announcement(EventKind.reckoning, g.round + 1);
      expect(g.validate(PlayCard(p, DevCard.stormHarvest)), contains('Flood or Volcano'));
    });

    test('an Earthshaker moves the crater one tile, and the Volcano erupts there', () {
      final g = warned((g) => Announcement(EventKind.volcano, 5, crater: Hex.origin));
      g.players[0].cards.add(DevCard.earthshaker);
      final to = g.craterMoves().first;
      expect(g.craterMoves(), hasLength(6));
      expect(g.validate(PlayCard(0, DevCard.earthshaker, tile: Hex.origin)), contains('next to it'));
      g.apply(PlayCard(0, DevCard.earthshaker, tile: to));
      expect(g.next!.crater, to);
      expect(g.next!.round, 5);
      g.totem = null;
      g.apply(EndTurn(0));
      playToRound(g, 5);
      expect(g.lastEvent!.crater, to);
      for (final h in Rules.volcanoTiles(to)) {
        if (g.tiles[h]?.terrain.resource != null) expect(g.tiles[h]!.effect?.cause, EventKind.volcano);
      }
    });

    test('a Tide Turner makes one hit tile Rich instead of its own pattern', () {
      final g = warned((g) => Announcement(EventKind.flood, 5));
      g.totem = null;
      // a coast tile the Flood would hurt (Wheat or Stone: Shaken)
      final tile = Rules.floodTiles().firstWhere(
        (h) => Rules.effects[EventKind.flood]![g.tiles[h]!.terrain.resource] == Pattern.shaken,
      );
      g.players[0].cards.add(DevCard.tideTurner);
      expect(g.validate(PlayCard(0, DevCard.tideTurner, tile: Hex.origin)), contains('will hit'));
      g.apply(PlayCard(0, DevCard.tideTurner, tile: tile));
      expect(g.turned, {tile});
      expect(g.turnableTiles(), isNot(contains(tile)));
      g.apply(EndTurn(0));
      playToRound(g, 5);
      expect(g.tiles[tile]!.effect!.pattern, Pattern.rich);
      expect(g.tiles[tile]!.multiplier(5), 2);
      expect(g.turned, isEmpty);
      expect(g.log.any((l) => l.contains('Tide Turner holds')), isTrue);
    });

    test('a Storm Harvest pays 1 per Inn and 2 per Guildhall on the hit tiles, at most 5', () {
      final g = warned((g) => Announcement(EventKind.flood, 5));
      g.totem = null;
      // one Inn of player 0 on a coast tile, one Guildhall on another
      final coast = Rules.floodTiles().where((h) => g.tiles[h]!.terrain.resource != null).toList();
      g.buildings.removeWhere((v, b) => b.owner == 0 && !b.home);
      final home = g.buildings.entries.firstWhere((e) => e.value.owner == 0).key;
      g.buildings.remove(home);
      final innAt = coast[0].corners.firstWhere((v) => v.hexes.where(g.tiles.containsKey).length == 1);
      final hallAt = coast[3].corners.firstWhere((v) => v.hexes.where(g.tiles.containsKey).length == 1);
      g.buildings[innAt] = Building(0, home: true);
      g.buildings[hallAt] = Building(0, home: false)..guildhall = true;
      g.players[0].cards.add(DevCard.stormHarvest);
      g.apply(PlayCard(0, DevCard.stormHarvest));
      expect(g.harvesting, {0});
      g.apply(EndTurn(0));
      // the rest of round 4 may hand player 0 cards from rolls: count the harvest from the log
      playToRound(g, 5);
      int gathered(Game g) {
        final line = g.log.firstWhere((l) => l.contains('Storm Harvest gathers'));
        return RegExp(r'(\d+) ').allMatches(line.split('gathers').last).fold(0, (a, m) => a + int.parse(m[1]!));
      }

      expect(gathered(g), 3, reason: '1 for the Inn, 2 for the Guildhall');
      expect(g.harvesting, isEmpty);

      // the cap: 5 cards at most
      final h = warned((g) => Announcement(EventKind.flood, 5));
      h.totem = null;
      // 3 Guildhalls would bring 6 (few enough points that nobody wins meanwhile)
      h.buildings.removeWhere((v, b) => b.owner == 0 && !b.home);
      var halls = 0;
      for (final t in Rules.floodTiles()) {
        if (h.tiles[t]!.terrain.resource == null || halls == 3) continue;
        final v = t.corners.firstWhere((v) => v.hexes.where(h.tiles.containsKey).length == 1);
        if (!h.spotFree(v)) continue;
        h.buildings[v] = Building(0, home: false)..guildhall = true;
        halls++;
      }
      expect(halls, 3);
      h.players[0].cards.add(DevCard.stormHarvest);
      h.apply(PlayCard(0, DevCard.stormHarvest));
      h.apply(EndTurn(0));
      playToRound(h, 5);
      expect(gathered(h), Rules.harvestCap);
    });

    test('Rise from Ash builds a free Inn, on a ruin with no Passage after the Reckoning', () {
      final (g, p) = rolled();
      g.players[p].cards.add(DevCard.riseFromAsh);
      final far = g.allVertices.firstWhere((v) => g.spotFree(v) && !g.touchesOwnPassage(v, p));
      expect(g.validate(PlayCard(p, DevCard.riseFromAsh, at: far)), isNotNull);
      g.ruins.add(far);
      expect(g.validate(PlayCard(p, DevCard.riseFromAsh), anyTarget: true), isNull);
      expect(g.riseSpots(p), contains(far));
      final inns = g.inns(p);
      g.apply(PlayCard(p, DevCard.riseFromAsh, at: far));
      expect(g.inns(p), inns + 1);
      expect(g.ruins, isNot(contains(far)));
      expect(g.players[p].hand.isEmpty, isTrue, reason: 'it costs nothing');
    });

    test('a Secret Passage runs past a rival building, and opens that corner for good', () {
      final (g, p) = rolled();
      final q = (p + 1) % g.playerCount;
      // a Passage of p's ending at a corner with a rival building
      final mine = g.passages.entries.firstWhere((e) => e.value == p).key;
      final end = mine.ends.firstWhere((v) => g.buildings[v]?.owner != p);
      g.buildings[end] = Building(q, home: false);
      final beyond = end.edges.firstWhere((e) => e != mine && !g.passages.containsKey(e) && g.edgeOnIsland(e));
      expect(g.passageConnects(beyond, p), isFalse);
      expect(g.secretSpots(p), contains(beyond));
      g.players[p].cards.add(DevCard.secretPassage);
      g.apply(PlayCard(p, DevCard.secretPassage, side: beyond));
      expect(g.passages[beyond], p);
      expect(g.players[p].secretCorners, contains(end));
      // from now on, ordinary Passages may pass that corner too
      final other = end.edges.where((e) => !g.passages.containsKey(e) && g.edgeOnIsland(e));
      for (final e in other) {
        expect(g.passageConnects(e, p), isTrue);
      }
      expect(g.players[p].hand.isEmpty, isTrue, reason: 'it costs nothing');
    });

    test('a Hidden Cove founds a 2:1 harbour by one of your buildings', () {
      final (g, p) = rolled();
      // put a building of p's on the coast, away from every harbour
      final taken = {for (final h in g.harbours) ...h.side.ends};
      final side = g.coastSides.firstWhere(
        (e) => e.ends.every((v) => !taken.contains(v) && g.spotFree(v)) && !g.harbours.any((h) => h.side == e),
      );
      g.buildings[side.ends.first] = Building(p, home: false);
      expect(g.coveSides(p), contains(side));
      g.players[p].cards.add(DevCard.hiddenCove);
      expect(g.validate(PlayCard(p, DevCard.hiddenCove, side: side)), contains('resource'));
      final inland = g.allEdges.firstWhere((e) => g.tiles.containsKey(e.a) && g.tiles.containsKey(e.b));
      expect(g.validate(PlayCard(p, DevCard.hiddenCove, side: inland, picks: [Resource.clay])), contains('coast'));
      expect(g.tradeRate(p, Resource.clay), greaterThan(2));
      g.apply(PlayCard(p, DevCard.hiddenCove, side: side, picks: [Resource.clay]));
      expect(g.harbours, hasLength(10));
      expect(g.tradeRate(p, Resource.clay), 2);
      expect(g.coveSides(p), isNot(contains(side)));
    });

    test('the new cards survive a save: actions round-trip through JSON and replay', () {
      final actions = [
        PlayCard(0, DevCard.earthshaker, tile: Hex.origin),
        PlayCard(1, DevCard.secretPassage, side: Edge(Hex.origin, Hex.origin.neighbors.first)),
        PlayCard(2, DevCard.hiddenCove, side: Edge(Hex.origin, Hex.origin.neighbors.first), picks: [Resource.fish]),
        PlayCard(3, DevCard.riseFromAsh, at: Hex.origin.corners.first),
      ];
      for (final a in actions) {
        expect(
          jsonEncode(Action.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>).toJson()),
          jsonEncode(a.toJson()),
        );
      }
    });

    test('Ancient Relics carry names, in the order they are drawn', () {
      final (g, p) = rolled();
      final me = g.players[p];
      g.deck
        ..add(DevCard.relic)
        ..add(DevCard.relic);
      me.hand.add(Rules.cardCost);
      me.hand.add(Rules.cardCost);
      g.apply(BuyCard(p));
      g.apply(BuyCard(p));
      expect(me.relics, Rules.relicNames.take(2));
    });

    test('bots play every new card in bot games', () {
      final seen = <DevCard>{};
      for (var seed = 1; seed <= 40 && seen.length < 6; seed++) {
        final g = newGame(seed: seed);
        final bots = [for (var i = 0; i < 4; i++) Bot(i)];
        for (var i = 0; i < 4000 && !g.isOver; i++) {
          final a = bots[g.actor].decide(g);
          if (a is PlayCard && a.card.index >= DevCard.earthshaker.index) seen.add(a.card);
          g.apply(a);
        }
      }
      expect(
        seen,
        containsAll([
          DevCard.earthshaker,
          DevCard.tideTurner,
          DevCard.stormHarvest,
          DevCard.riseFromAsh,
          DevCard.secretPassage,
          DevCard.hiddenCove,
        ]),
      );
    });

    test('hidden Relics count towards the win', () {
      final (g, p) = rolled();
      final me = g.players[p];
      me.cards.addAll(List.filled(Rules.targetPoints - g.points(p) - 1, DevCard.relic));
      expect(g.isOver, isFalse);
      g.deck.add(DevCard.relic);
      me.hand.add(Rules.cardCost);
      g.apply(BuyCard(p));
      expect(g.reached, [p]);
      finishRound(g);
      expect(g.winner, p);
      expect(g.validate(PlayCard(p, DevCard.relic)), isNotNull);
    });

    test('lore cards survive JSON', () {
      for (final a in [
        BuyCard(1),
        PlayCard(2, DevCard.bounty, picks: const [Resource.wood, Resource.fish]),
        PlayCard(0, DevCard.ward, at: Hex.origin.corners.first),
        PlayCard(3, DevCard.totem),
      ]) {
        expect(Action.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>).toJson(), a.toJson());
      }
    });
  });

  test('when a person runs out of time, the bot only finishes their turn and spends nothing', () {
    final g = afterSetup(seed: 3);
    final p = g.current;
    final bot = Bot(p);
    g.players[p].hand.add(Bag({for (final r in Resource.values) r: 5}));
    var moves = 0;
    while (g.current == p && moves++ < 10) {
      final a = bot.finish(g);
      expect(a, anyOf(isA<Roll>(), isA<PlaceTotem>(), isA<EndTurn>()));
      g.apply(a);
    }
    expect(g.current, isNot(p));
  });

  group('play-test round 2', () {
    test('fishing grounds are not only on the coast', () {
      final inland = [
        for (var seed = 1; seed <= 30; seed++)
          ...newGame(seed: seed).tiles.values.where((t) => t.terrain == Terrain.fishery && t.hex.ring < 2),
      ];
      expect(inland, isNotEmpty);
    });

    test('Floods and Volcanoes come equally often: never more than one apart', () {
      for (var seed = 1; seed <= 20; seed++) {
        final g = newGame(seed: seed);
        final bots = [for (var i = 0; i < 4; i++) Bot(i)];
        while (!g.isOver && g.round < 60) {
          botStep(g, bots);
          expect((g.floods - g.volcanoes).abs(), lessThanOrEqualTo(1));
        }
        if (g.round >= 15) expect(g.floods + g.volcanoes, greaterThan(1));
      }
    });

    test('on a 7, everyone over 7 cards discards half, in turn, before the totem moves', () {
      final g = afterSetup(seed: 2);
      final p = g.current, q = (p + 1) % 4;
      for (final i in [p, q]) {
        g.players[i].hand
          ..subtract(g.players[i].hand.copy())
          ..add(Bag({Resource.wood: 5, Resource.clay: 4})); // 9 cards: discard 4
      }
      final other = (p + 2) % 4;
      g.players[other].hand
        ..subtract(g.players[other].hand.copy())
        ..add(Bag({Resource.fish: 7})); // exactly 7: keeps them
      // roll until a 7, keeping the hands as set
      for (;;) {
        g.apply(Roll(g.current));
        if (g.placingTotem) break;
        g.rolled = false;
        g.dice = null;
      }
      expect(g.discarding, [p, q]);
      expect(g.actor, p);
      expect(g.validate(Discard(p, Bag({Resource.wood: 3}))), contains('exactly 4'));
      expect(g.validate(PlaceTotem(p, g.tiles.keys.first)), contains('Discard'));
      g.apply(Discard(p, Bag({Resource.wood: 4})));
      expect(g.actor, q);
      g.apply(Bot(q).decide(g));
      expect(g.players[q].hand.total, 5);
      expect(g.players[other].hand.total, 7);
      expect(g.actor, p);
      expect(g.placingTotem, isTrue);
    });

    test('an offer to several players: each answers in turn, the first to accept trades', () {
      final g = afterSetup();
      final p = g.current;
      g.apply(Roll(p));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(p).decide(g));
      final a = (p + 1) % 4, b = (p + 2) % 4, c = (p + 3) % 4;
      for (final i in [p, a, b, c]) {
        g.players[i].hand
          ..subtract(g.players[i].hand.copy())
          ..add(Bag({Resource.wood: 1, Resource.fish: 1}));
      }
      g.apply(OfferTrade(p, a, Bag({Resource.wood: 1}), Bag({Resource.fish: 1}), also: [b, c]));
      expect(g.actor, a);
      g.apply(AnswerOffer(a, accept: false));
      expect(g.actor, b);
      expect(g.offer!.open, [b, c]);
      g.apply(AnswerOffer(b, accept: true));
      expect(g.offer, isNull);
      expect(g.players[b].hand.toJson(), {'wood': 2});
      expect(g.players[c].hand.total, 2, reason: 'c never had to answer');
      expect(g.validate(OfferTrade(p, a, Bag({Resource.fish: 1}), Bag(), also: [a])), contains('once'));
      final json = OfferTrade(p, a, Bag({Resource.wood: 1}), Bag(), also: [b]).toJson();
      expect(Action.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>).toJson(), json);
    });
  });

  group('whole games', () {
    for (final players in [3, 4]) {
      test('$players bots finish games, and a replay of the actions gives the same game', () {
        for (var seed = 1; seed <= 40; seed++) {
          final g = newGame(players: players, seed: seed);
          final bots = [for (var i = 0; i < players; i++) Bot(i)];
          while (!g.isOver && g.round < 150) {
            botStep(g, bots);
          }
          expect(g.isOver, isTrue, reason: 'seed $seed stalled in round ${g.round}');
          final again = Game.replay(g.config, [
            for (final a in g.history) Action.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>),
          ]);
          expect(again.log, g.log);
          expect(again.winner, g.winner);
        }
      });
    }

    test('matches saved before the Dec 16 renaming (Bunker, Tunnel, Stronghold, Sappers) still load', () {
      const old = {
        'placeInn': 'placeBunker',
        'placePassage': 'placeTunnel',
        'buildPassage': 'buildTunnel',
        'buildInn': 'buildBunker',
        'buildGuildhall': 'buildStronghold',
      };
      final seen = <String>{};
      for (var seed = 1; seed <= 10; seed++) {
        final g = newGame(players: 4, seed: seed);
        final bots = [for (var i = 0; i < 4; i++) Bot(i)];
        while (!g.isOver && g.round < 150) {
          botStep(g, bots);
        }
        final saved = [
          for (final a in g.history)
            {
              ...a.toJson(),
              'type': old[a.type] ?? a.type,
              if (a is PlayCard && a.card == DevCard.masons) 'card': 'sappers',
            },
        ];
        seen.addAll([for (final j in saved) j['type'] as String]);
        final again = Game.replay(g.config, [
          for (final j in saved) Action.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>),
        ]);
        expect(again.log, g.log);
        expect(again.winner, g.winner);
      }
      expect(seen, containsAll(old.values));
      final masons = Action.fromJson({'type': 'playCard', 'player': 0, 'card': 'sappers'}) as PlayCard;
      expect(masons.card, DevCard.masons);
    });
  });

  test('the Reckoning leaves ruins where Inns fell, and building there clears them', () {
    var seen = false;
    for (var seed = 1; seed < 40 && !seen; seed++) {
      final g = Game(GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']));
      for (var i = 0; i < 4000 && !g.isOver; i++) {
        final before = Set.of(g.buildings.keys);
        g.apply(Bot(g.actor).decide(g));
        final fell = before.where((v) => !g.buildings.containsKey(v));
        if (fell.isNotEmpty) {
          seen = true;
          expect(g.ruins, containsAll(fell));
        }
        expect(g.ruins.where(g.buildings.containsKey), isEmpty);
      }
    }
    expect(seen, isTrue, reason: 'no game had an Inn destroyed');
  });

  group('audit fixes (Dec 13)', () {
    test('offers, counter-offers and discards with negative counts are refused', () {
      final g = afterSetup();
      g.apply(Roll(0));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(0).decide(g));
      // "give -5 Wood" would hand the offerer 5 Wood when accepted
      final sneaky = OfferTrade(0, 1, Bag({Resource.wood: -5}), Bag({Resource.clay: 1}));
      expect(g.validate(sneaky), isNotNull);
      final sneakyAsk = OfferTrade(0, 1, Bag(), Bag({Resource.clay: -3}));
      expect(g.validate(sneakyAsk), isNotNull);
      // the same move arriving as JSON (from another device) is refused too
      final viaJson = Action.fromJson(jsonDecode(jsonEncode(sneaky.toJson())) as Map<String, dynamic>);
      expect(g.validate(viaJson), isNotNull);
    });

    test('a discard with a negative count is refused', () {
      for (var seed = 1; seed < 200; seed++) {
        final g = afterSetup(seed: seed);
        // stuff a hand over the limit, then roll until a 7
        g.players[1].hand.add(Bag({Resource.wood: 6, Resource.stone: 4}));
        for (var i = 0; i < 40 && g.discarding.isEmpty; i++) {
          g.apply(Roll(g.current));
          if (g.discarding.isNotEmpty) break;
          if (g.placingTotem) g.apply(Bot(g.current).decide(g));
          g.apply(EndTurn(g.current));
        }
        if (g.discarding.isEmpty) continue;
        final p = g.discarding.first;
        final owed = g.discardOwed[p]!;
        const r = Resource.wood, other = Resource.clay;
        g.players[p].hand[r] = owed + 1;
        // total is right, but one count is negative: that would add a card
        final cheat = Discard(p, Bag({r: owed + 1, other: -1}));
        expect(cheat.cards.total, owed);
        expect(g.validate(cheat), isNotNull);
        return;
      }
      fail('no 7 came up');
    });

    test('bots offer trades to players, at most once a turn', () {
      var offers = 0;
      for (var seed = 1; seed <= 10; seed++) {
        final g = newGame(seed: seed);
        final bots = [for (var i = 0; i < 4; i++) Bot(i)];
        var offeredThisTurn = false;
        while (!g.isOver && g.round < 150) {
          final a = bots[g.actor].decide(g);
          if (a is EndTurn) offeredThisTurn = false;
          if (a is OfferTrade) {
            expect(offeredThisTurn, isFalse, reason: 'seed $seed: a second offer in one turn');
            offeredThisTurn = true;
            offers++;
            expect(a.give.total, 1);
            expect(a.get.total, 1);
          }
          g.apply(a);
        }
      }
      expect(offers, greaterThan(0));
    });

    test('a bot turns down an offer from a player about to win', () {
      final g = afterSetup();
      g.apply(Roll(0));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(0).decide(g));
      // give player 0 enough Guildhalls to be 2 points from winning
      final mine = [
        for (final e in g.buildings.entries)
          if (e.value.owner == 0) e.key,
      ];
      for (final v in mine) {
        g.buildings[v]!.guildhall = true;
      }
      for (final v in g.allVertices.where(g.spotFree).take(4)) {
        g.buildings[v] = Building(0, home: false);
      }
      expect(g.publicPoints(0), greaterThanOrEqualTo(Rules.targetPoints - 2));
      // a gift the bot would otherwise always take
      g.players[0].hand.add(Bag({Resource.wood: 3}));
      g.apply(OfferTrade(0, 1, Bag({Resource.wood: 3}), Bag()));
      expect(Bot(1).decide(g), isA<AnswerOffer>().having((a) => a.accept, 'accept', isFalse));
    });
  });

  group('Dec 18 match polish: totem, offers, chronicle', () {
    test('the totem must leave its tile, and only ${Rules.offersPerTurn} offers fit in a turn', () {
      final g = afterSetup(players: 3, seed: 5);
      final h = g.tiles.keys.first;
      g
        ..totem = h
        ..rolled = true
        ..placingTotem = true;
      expect(g.validate(PlaceTotem(g.current, h, from: g.totemVictims(h, g.current).firstOrNull)), isNotNull);
      g.placingTotem = false;
      final me = g.current, other = (me + 1) % 3;
      g.players[me].hand.add(Bag({Resource.wood: 5}));
      for (var i = 0; i < Rules.offersPerTurn; i++) {
        g
          ..apply(OfferTrade(me, other, Bag({Resource.wood: 1}), Bag({Resource.clay: 1})))
          ..apply(CancelOffer(me));
      }
      expect(g.validate(OfferTrade(me, other, Bag({Resource.wood: 1}), Bag({Resource.clay: 1}))), isNotNull);
      g.apply(EndTurn(me));
      expect(g.offersMade, 0);
    });

    test('every chronicle line knows its round', () {
      final g = afterSetup(players: 3, seed: 9);
      playToRound(g, 4);
      expect(g.logRounds.length, g.log.length);
      expect(g.logRounds.first, 0);
      expect(g.logRounds.last, g.round);
      for (var i = 1; i < g.logRounds.length; i++) {
        expect(g.logRounds[i], greaterThanOrEqualTo(g.logRounds[i - 1]));
      }
    });
  });

  group('Dec 14: fair seats, bot levels', () {
    test('equal turns: the round is played out, and a tie goes to whoever got there first', () {
      final g = afterSetup(players: 3);
      final p = g.current; // seat 0
      g.apply(Roll(p));
      discardAll(g);
      if (g.placingTotem) g.apply(Bot(p).decide(g));
      // seat 0 and seat 2 both reach the target this round; seat 0 first
      void give(int who, int pts) {
        while (g.points(who) < pts) {
          g.players[who].cards.add(DevCard.relic);
        }
      }

      give(0, Rules.targetPoints);
      g.apply(EndTurn(0));
      expect(g.reached, [0]);
      expect(g.isOver, isFalse);
      give(2, Rules.targetPoints);
      finishRound(g);
      expect(g.winner, 0, reason: 'tied, but seat 0 got there first');

      final h = afterSetup(players: 3);
      h.apply(Roll(0));
      discardAll(h);
      if (h.placingTotem) h.apply(Bot(0).decide(h));
      while (h.points(0) < Rules.targetPoints) {
        h.players[0].cards.add(DevCard.relic);
      }
      h.apply(EndTurn(0));
      while (h.points(1) < Rules.targetPoints + 1) {
        h.players[1].cards.add(DevCard.relic);
      }
      finishRound(h);
      expect(h.winner, 1, reason: 'a higher score in the final round wins');
    });

    test('every bot level finishes matches, and Easy bots are deterministic', () {
      for (final level in BotLevel.values) {
        for (var seed = 1; seed <= 4; seed++) {
          final g = newGame(players: 3, seed: seed);
          final bots = [for (var i = 0; i < 3; i++) Bot(i, level: i == 0 ? level : BotLevel.normal)];
          while (!g.isOver && g.round < 150) {
            g.apply(bots[g.actor].decide(g));
          }
          expect(g.isOver, isTrue, reason: '${level.name} seed $seed');
          final again = Game.replay(g.config, g.history);
          expect(again.winner, g.winner);
        }
      }
      final a = afterSetup(players: 3), b = afterSetup(players: 3);
      expect(Bot(0, level: BotLevel.easy).decide(a).toJson(), Bot(0, level: BotLevel.easy).decide(b).toJson());
    });
  });
}
