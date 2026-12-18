/// A simple bot: good enough to fill empty seats and to simulate whole matches for balancing.
/// It only looks at public information and its own hand.
library;

import 'dart:math' as math;

import 'actions.dart';
import 'game.dart';
import 'geometry.dart';
import 'rng.dart';
import 'rules.dart';

/// How well a bot plays.
enum BotLevel {
  easy('Easy', 'Plays loosely: picks so-so spots, rarely trades, and is happy to help you.'),
  normal('Normal', 'A fair opponent: builds steadily, trades when it helps.'),
  hard('Hard', 'Plans its start, guards against the leader, and never helps whoever is ahead.');

  const BotLevel(this.label, this.text);
  final String label;
  final String text;
}

class Bot {
  Bot(this.seat, {this.level = BotLevel.normal});
  final int seat;
  final BotLevel level;

  bool get _easy => level == BotLevel.easy;
  bool get _hard => level == BotLevel.hard;

  /// A random number for an Easy bot's loose play, the same on every device: it comes from
  /// the match and how far it has gone.
  int _roll(Game g, int max) => Rng(g.config.seed * 31 + g.history.length * 7 + seat).nextInt(max);

  /// The bot's next move. Call again after applying it until it ends its turn.
  Action decide(Game g) {
    if (g.phase == Phase.setup) return _setup(g);
    if (g.discarding.firstOrNull == seat) return _discard(g);
    final o = g.offer;
    if (o != null && o.to == seat) return AnswerOffer(seat, accept: _wants(g, o));
    if (g.placingTotem) return _totem(g);
    final me = g.players[seat];
    // A Totem Call before rolling: the lore counts towards the Island Warden.
    if (!g.rolled && !g.cardPlayed && me.playable(DevCard.totem) > 0) return PlayCard(seat, DevCard.totem);
    if (!g.rolled) return Roll(seat);
    final hand = me.hand;
    final card = _card(g);
    if (card != null) return card;
    // Free Passages from Masons.
    if (g.freePassages > 0) {
      final e =
          _bestPassage(g, g.passageSpots(seat)) ?? (g.passageSpots(seat).isEmpty ? null : g.passageSpots(seat).first);
      if (e != null) return BuildPassage(seat, e);
    }

    // Expeditions: one free resource from each Guildhall.
    for (final MapEntry(key: v, value: b) in g.buildings.entries) {
      if (b.owner != seat || !b.guildhall || g.expeditionsUsed.contains(v)) continue;
      final options = [
        for (final h in g.expeditionTiles(v))
          if (g.expeditionYield(h) > 0) h,
      ];
      if (options.isEmpty) continue;
      final need = _need(g);
      int score(Hex h) => g.expeditionYield(h) * 100 + _wish(g, need, g.tiles[h]!.terrain.resource!);
      options.sort((x, y) => score(y).compareTo(score(x)));
      return Expedition(seat, v, options.first);
    }

    final reckoningNext = g.next?.kind == EventKind.reckoning;

    // Guildhalls first: they survive the Reckoning.
    if (g.guildhalls(seat) < Rules.maxGuildhalls && hand.covers(Rules.cost(BuildKind.guildhall))) {
      final mine = [
        for (final e in g.buildings.entries)
          if (e.value.owner == seat && !e.value.guildhall) e.key,
      ];
      if (mine.isNotEmpty) {
        mine.sort((x, y) => _value(g, y).compareTo(_value(g, x)));
        return BuildGuildhall(seat, mine.first);
      }
    }
    // A new Inn would only be destroyed by an announced Reckoning.
    if (!reckoningNext && g.inns(seat) < Rules.maxInns && hand.covers(Rules.cost(BuildKind.inn))) {
      final spots = g.innSpots(seat);
      if (spots.isNotEmpty) {
        spots.sort((x, y) => _value(g, y).compareTo(_value(g, x)));
        return BuildInn(seat, spots.first);
      }
    }
    // Build Passages towards a building spot when there is none to build on.
    if (!reckoningNext &&
        g.innSpots(seat).isEmpty &&
        g.passageCount(seat) < Rules.maxPassages &&
        hand.covers(Rules.cost(BuildKind.passage))) {
      final e = _bestPassage(g, g.passageSpots(seat));
      if (e != null) return BuildPassage(seat, e);
    }
    // A lore card when there is nothing better to build.
    if (g.deck.isNotEmpty && hand.covers(Rules.cardCost) && _target(g) != BuildKind.guildhall) {
      return BuyCard(seat);
    }
    // Ask the other players first: a 1-for-1 swap beats the bank's rate.
    final offer = _offer(g);
    if (offer != null) return offer;
    // Bank trade when it brings the next build closer.
    final target = _target(g);
    if (target != null) {
      final short = hand.shortfall(Rules.cost(target));
      if (!short.isEmpty) {
        final cost = Rules.cost(target);
        final spare = [
          for (final r in Resource.values)
            if (hand[r] - cost[r] >= g.tradeRate(seat, r)) r,
        ]..sort((x, y) => (hand[y] - cost[y]).compareTo(hand[x] - cost[x]));
        final missing = [
          for (final r in Resource.values)
            if (short[r] > 0) r,
        ];
        if (spare.isNotEmpty && missing.isNotEmpty) return BankTrade(seat, spare.first, missing.first);
      }
    }
    return EndTurn(seat);
  }

  /// The least a bot does for a person whose time ran out: only what the turn needs (place,
  /// decline an offer, roll, move the totem, end), never spending their hand.
  Action finish(Game g) {
    if (g.phase == Phase.setup) return _setup(g);
    if (g.discarding.firstOrNull == seat) return randomDiscard(g, seat);
    final o = g.offer;
    if (o != null && o.to == seat) return AnswerOffer(seat, accept: false);
    if (o != null && o.from == seat) return CancelOffer(seat);
    if (g.placingTotem) return _totem(g);
    if (!g.rolled) return Roll(seat);
    return EndTurn(seat);
  }

  /// For a person whose time to discard ran out: the cards they owe, picked at random from
  /// their hand (the same pick on every device: the draw is seeded by the match).
  static Discard randomDiscard(Game g, int p) {
    final rng = math.Random(g.config.seed * 7919 + g.history.length * 31 + p);
    final pool = [
      for (final r in Resource.values)
        for (var i = 0; i < g.players[p].hand[r]; i++) r,
    ];
    final out = Bag();
    for (var i = 0; i < (g.discardOwed[p] ?? 0) && pool.isNotEmpty; i++) {
      final r = pool.removeAt(rng.nextInt(pool.length));
      out[r] = out[r] + 1;
    }
    return Discard(p, out);
  }

  /// Gives up what it needs least: the most plentiful cards beyond its next build.
  Discard _discard(Game g) {
    final hand = g.players[seat].hand.copy();
    final need = Rules.cost(_target(g) ?? BuildKind.inn);
    final out = Bag();
    for (var i = 0; i < g.discardOwed[seat]!; i++) {
      Resource? pick;
      var spare = -99;
      for (final r in Resource.values) {
        if (hand[r] == 0) continue;
        final s = hand[r] - need[r];
        if (s > spare) {
          spare = s;
          pick = r;
        }
      }
      hand[pick!] = hand[pick] - 1;
      out[pick] = out[pick] + 1;
    }
    return Discard(seat, out);
  }

  // ---- Lore cards ---------------------------------------------------------------------------

  /// A lore card worth playing now, if any.
  PlayCard? _card(Game g) {
    if (g.cardPlayed) return null;
    final me = g.players[seat];
    bool can(DevCard c) => me.playable(c) > 0;
    final storm = _stormCard(g, can);
    if (storm != null) return storm;
    // Guard the best building when the Reckoning is coming.
    if (can(DevCard.ward) && g.next?.kind == EventKind.reckoning) {
      final mine = [
        for (final e in g.buildings.entries)
          if (e.value.owner == seat && (!e.value.home || e.value.guildhall) && !e.value.warded) e.key,
      ];
      if (mine.isNotEmpty) {
        double worth(Vertex v) => (g.buildings[v]!.guildhall ? 100 : 0) + _value(g, v);
        mine.sort((x, y) => worth(y).compareTo(worth(x)));
        return PlayCard(seat, DevCard.ward, at: mine.first);
      }
    }
    if (can(DevCard.masons) && g.innSpots(seat).isEmpty && g.validate(PlayCard(seat, DevCard.masons)) == null) {
      return PlayCard(seat, DevCard.masons);
    }
    // A free Inn, unless the Reckoning is about to take it again.
    if (can(DevCard.riseFromAsh) && g.next?.kind != EventKind.reckoning && g.inns(seat) < Rules.maxInns) {
      final spots = g.riseSpots(seat)..sort((x, y) => _value(g, y).compareTo(_value(g, x)));
      if (spots.isNotEmpty) return PlayCard(seat, DevCard.riseFromAsh, at: spots.first);
    }
    if (can(DevCard.secretPassage) && g.innSpots(seat).isEmpty && g.passageCount(seat) < Rules.maxPassages) {
      final e = _bestPassage(g, g.secretSpots(seat));
      if (e != null) return PlayCard(seat, DevCard.secretPassage, side: e);
    }
    // A harbour for what the bot makes most, if it has no 2:1 for it yet.
    if (can(DevCard.hiddenCove)) {
      final sides = g.coveSides(seat);
      final made = {for (final r in Resource.values) r: 0.0};
      for (final MapEntry(key: v, value: b) in g.buildings.entries) {
        if (b.owner != seat) continue;
        for (final h in v.hexes) {
          final t = g.tiles[h];
          if (t?.terrain.resource == null || t!.number == null) continue;
          made[t.terrain.resource!] = made[t.terrain.resource!]! + Rules.pips(t.number!) * (b.guildhall ? 2 : 1);
        }
      }
      final kinds = Resource.values.where((r) => g.tradeRate(seat, r) > Rules.specialHarbourRate).toList()
        ..sort((x, y) => made[y]!.compareTo(made[x]!));
      if (sides.isNotEmpty && kinds.isNotEmpty && made[kinds.first]! >= 5) {
        return PlayCard(seat, DevCard.hiddenCove, side: sides.first, picks: [kinds.first]);
      }
    }
    final need = _need(g);
    if (can(DevCard.bounty) && need.total > 0) {
      final picks = <Resource>[
        for (final r in Resource.values)
          for (var i = 0; i < need[r]; i++) r,
      ];
      while (picks.length < Rules.bountyTake) {
        picks.add(picks.isEmpty ? Resource.stone : picks.first);
      }
      return PlayCard(seat, DevCard.bounty, picks: picks.take(Rules.bountyTake).toList());
    }
    if (can(DevCard.tribute)) {
      // Rivals' hands are hidden: guess what they hold from what their buildings produce.
      final rivalsHold = [
        for (var i = 0; i < g.playerCount; i++)
          if (i != seat) g.players[i].hand.total,
      ].fold(0, (a, b) => a + b);
      Resource? best;
      var most = 0.0;
      for (final r in Resource.values) {
        var guess = 0.0;
        for (final t in g.tiles.values) {
          if (t.terrain.resource != r || t.number == null) continue;
          for (final v in t.hex.corners) {
            final b = g.buildings[v];
            if (b != null && b.owner != seat) guess += Rules.pips(t.number!) * (b.guildhall ? 2 : 1);
          }
        }
        if (need[r] > 0) guess *= 1.5;
        if (guess > most) {
          most = guess;
          best = r;
        }
      }
      if (best != null && rivalsHold >= 4) return PlayCard(seat, DevCard.tribute, picks: [best]);
    }
    return null;
  }

  /// The Storm cards, played in the warning round before a Flood or Volcano.
  PlayCard? _stormCard(Game g, bool Function(DevCard) can) {
    final next = g.next;
    if (next == null || next.kind == EventKind.reckoning) return null;
    // Move the crater where it hurts rivals most and the bot least.
    if (can(DevCard.earthshaker) && next.kind == EventKind.volcano) {
      double hurt(Hex crater) => _strikeScore(g, {...Rules.volcanoTiles(crater), ?g.totem}, next.kind);
      final now = hurt(next.crater!);
      final moves = g.craterMoves()..sort((x, y) => hurt(y).compareTo(hurt(x)));
      if (moves.isNotEmpty && hurt(moves.first) > now + 2)
        return PlayCard(seat, DevCard.earthshaker, tile: moves.first);
    }
    // Turn the hit tile where the bot loses most into a Rich one.
    if (can(DevCard.tideTurner)) {
      double gain(Hex h) {
        final t = g.tiles[h]!;
        final boxes = Rules.effects[next.kind]![t.terrain.resource!]!.boxes;
        final lost = Pattern.rich.boxes.fold(0, (a, b) => a + b) - boxes.fold(0, (a, b) => a + b);
        return lost * _stake(g, h, mineOnly: true);
      }

      final tiles = g.turnableTiles()..sort((x, y) => gain(y).compareTo(gain(x)));
      if (tiles.isNotEmpty && gain(tiles.first) >= 6) return PlayCard(seat, DevCard.tideTurner, tile: tiles.first);
    }
    // A Storm Harvest when at least 2 of the bot's buildings (or a Guildhall) stand in the storm.
    if (can(DevCard.stormHarvest) && !g.harvesting.contains(seat)) {
      var n = 0;
      for (final h in g.nextTiles) {
        if (g.tiles[h]?.terrain.resource == null) continue;
        for (final v in h.corners) {
          final b = g.buildings[v];
          if (b != null && b.owner == seat) n += b.guildhall ? 2 : 1;
        }
      }
      if (n >= 2) return PlayCard(seat, DevCard.stormHarvest);
    }
    return null;
  }

  /// The bot's buildings on [h] minus everyone else's, weighted by the tile's dice odds
  /// (Guildhalls count double). With [mineOnly], only the bot's.
  double _stake(Game g, Hex h, {bool mineOnly = false}) {
    final t = g.tiles[h];
    if (t?.number == null) return 0;
    var s = 0.0;
    for (final v in h.corners) {
      final b = g.buildings[v];
      if (b == null || (mineOnly && b.owner != seat)) continue;
      final w = Rules.pips(t!.number!) * (b.guildhall ? 2.0 : 1.0);
      s += b.owner == seat ? w : -w;
    }
    return s;
  }

  /// How good a disaster of [kind] on [tiles] is for the bot: what it gains minus what it loses,
  /// against its rivals.
  double _strikeScore(Game g, Set<Hex> tiles, EventKind kind) {
    var s = 0.0;
    for (final h in tiles) {
      final r = g.tiles[h]?.terrain.resource;
      if (r == null) continue;
      final boxes = (g.turned.contains(h) ? Pattern.rich : Rules.effects[kind]![r]!).boxes;
      s += (boxes.fold(0, (a, b) => a + b) - boxes.length) * _stake(g, h);
    }
    return s;
  }

  // ---- Setup --------------------------------------------------------------------------------

  Action _setup(Game g) {
    final placed = g.setupInn;
    if (placed == null) {
      final spots = [
        for (final v in g.allVertices)
          if (g.spotFree(v)) v,
      ];
      final have = {
        for (final e in g.buildings.entries)
          if (e.value.owner == seat)
            for (final h in e.key.hexes) g.tiles[h]?.terrain.resource,
      };
      double score(Vertex v) {
        final fresh = {for (final h in v.hexes) g.tiles[h]?.terrain.resource}..removeAll(have);
        final harbour = g.harbours.any((h) => h.side.ends.contains(v));
        return _value(g, v) + 1.5 * fresh.whereType<Resource>().length + (harbour ? 1 : 0);
      }

      final scarce = _hard ? _scarcity(g) : const <Resource, double>{};
      double hardScore(Vertex v) {
        var s = 0.0;
        for (final h in v.hexes) {
          final t = g.tiles[h];
          final r = t?.terrain.resource;
          if (t == null || r == null || t.number == null) continue;
          s += Rules.pips(t.number!) * (scarce[r] ?? 1);
          if (!have.contains(r)) s += 1.5;
        }
        // a special harbour pays off when the spot makes its resource
        for (final hb in g.harbours) {
          if (!hb.side.ends.contains(v)) continue;
          final makes = v.hexes.any((h) => hb.resource != null && g.tiles[h]?.terrain.resource == hb.resource);
          s += hb.resource == null ? 1 : (makes ? 2.5 : 0.5);
        }
        return s;
      }

      spots.sort((x, y) => (_hard ? hardScore(y).compareTo(hardScore(x)) : score(y).compareTo(score(x))));
      // Easy bots pick one of the better spots, not the best.
      return PlaceInn(seat, spots[_easy ? _roll(g, math.min(8, spots.length)) : 0]);
    }
    final edges = [
      for (final e in placed.edges)
        if (g.edgeOnIsland(e) && !g.passages.containsKey(e)) e,
    ];
    return PlacePassage(seat, _bestPassage(g, edges) ?? edges.first);
  }

  /// How valuable each resource is on this island: scarce ones (few dice pips) count more.
  /// Stone and Wheat count a little extra, since Guildhalls need them.
  Map<Resource, double> _scarcity(Game g) {
    final pips = {for (final r in Resource.values) r: 0};
    for (final t in g.tiles.values) {
      final r = t.terrain.resource;
      if (r != null && t.number != null) pips[r] = pips[r]! + Rules.pips(t.number!);
    }
    final mean = pips.values.fold(0, (a, b) => a + b) / pips.length;
    return {
      for (final r in Resource.values)
        r: (mean / math.max(1, pips[r]!)).clamp(0.7, 1.5) * (r == Resource.stone || r == Resource.wheat ? 1.15 : 1),
    };
  }

  // ---- The totem ---------------------------------------------------------------------------

  /// Moves the totem where the next disaster (which also hits the totem's tile) hurts rivals
  /// most and helps the bot, and where it can take a resource from the leading rival.
  Action _totem(Game g) {
    // the totem must move: its own tile is not a choice
    final land = g.tiles.keys.where((h) => h != g.totem).toList()..sort();
    if (_easy) {
      // Easy bots put it on any tile with someone to rob, and rob whoever is there.
      final robbable = [
        for (final h in land)
          if (g.totemVictims(h, seat).isNotEmpty) h,
      ];
      final at = robbable.isEmpty ? land[_roll(g, land.length)] : robbable[_roll(g, robbable.length)];
      return PlaceTotem(seat, at, from: g.totemVictims(at, seat).firstOrNull);
    }
    // The kinds the next disaster may be, and how sure the bot is of it.
    final kind = g.next?.kind;
    final kinds = switch (kind) {
      EventKind.flood || EventKind.volcano => {kind!: 1.0},
      // Unknown or the Reckoning: the totem will probably still stand at the next disaster.
      _ => {EventKind.flood: 0.25, EventKind.volcano: 0.25},
    };
    double score(Hex h) {
      var s = 0.0;
      final t = g.tiles[h]!;
      final r = t.terrain.resource;
      // A tile the announced disaster hits anyway gains nothing from the totem.
      final alreadyHit = g.next?.tiles.contains(h) ?? false;
      if (r != null && t.number != null && !alreadyHit) {
        var stake = 0.0; // the bot's buildings on the tile minus everyone else's
        for (final v in h.corners) {
          final b = g.buildings[v];
          if (b == null) continue;
          final w = Rules.pips(t.number!) * (b.guildhall ? 2.0 : 1.0);
          stake += b.owner == seat ? w : -w;
        }
        for (final MapEntry(key: k, value: weight) in kinds.entries) {
          final boxes = Rules.effects[k]![r]!.boxes;
          final change = boxes.fold(0, (a, b) => a + b) - boxes.length; // -2, 0 or +2 rounds of output
          s += weight * change * stake;
        }
      }
      final victims = g.totemVictims(h, seat);
      if (victims.isNotEmpty)
        s += 3 + victims.map(g.publicPoints).reduce((a, b) => a > b ? a : b) * (_hard ? 1.5 : 0.5);
      return s;
    }

    var best = land.first;
    var bestScore = score(best);
    for (final h in land.skip(1)) {
      final x = score(h);
      if (x > bestScore) {
        bestScore = x;
        best = h;
      }
    }
    final victims = g.totemVictims(best, seat)
      ..sort((a, b) {
        final byPoints = g.publicPoints(b).compareTo(g.publicPoints(a));
        return byPoints != 0 ? byPoints : g.players[b].hand.total.compareTo(g.players[a].hand.total);
      });
    return PlaceTotem(seat, best, from: victims.isEmpty ? null : victims.first);
  }

  // ---- Judging ------------------------------------------------------------------------------

  /// How productive a corner is: the dice odds of the tiles around it.
  double _value(Game g, Vertex v) {
    var sum = 0.0;
    for (final h in v.hexes) {
      final t = g.tiles[h];
      if (t == null || t.number == null) continue;
      sum += Rules.pips(t.number!);
    }
    return sum;
  }

  /// The Passage that leads closest to the best free building spot.
  Edge? _bestPassage(Game g, List<Edge> options) {
    Edge? best;
    var bestScore = 0.0;
    for (final e in options) {
      var s = 0.0;
      for (final end in e.ends) {
        if (g.spotFree(end) && g.onIsland(end)) s = s > _value(g, end) ? s : _value(g, end);
        for (final n in end.neighbors) {
          if (g.spotFree(n)) s = s > 0.6 * _value(g, n) ? s : 0.6 * _value(g, n);
        }
      }
      if (s > bestScore) {
        bestScore = s;
        best = e;
      }
    }
    return best;
  }

  /// What the bot is saving for.
  BuildKind? _target(Game g) {
    final hand = g.players[seat].hand;
    final options = <BuildKind>[
      if (g.inns(seat) > 0 && g.guildhalls(seat) < Rules.maxGuildhalls) BuildKind.guildhall,
      if (g.next?.kind != EventKind.reckoning) ...[
        if (g.inns(seat) < Rules.maxInns && g.innSpots(seat).isNotEmpty) BuildKind.inn,
        if (g.innSpots(seat).isEmpty && g.passageCount(seat) < Rules.maxPassages) BuildKind.passage,
      ],
    ];
    if (options.isEmpty) return null;
    options.sort((x, y) => hand.shortfall(Rules.cost(x)).total.compareTo(hand.shortfall(Rules.cost(y)).total));
    return options.first;
  }

  Bag _need(Game g) {
    final t = _target(g);
    return t == null ? Bag() : g.players[seat].hand.shortfall(Rules.cost(t));
  }

  /// How much the bot wants one more [r]: what it is missing first, then what it has least of.
  int _wish(Game g, Bag need, Resource r) => need[r] * 10 - g.players[seat].hand[r];

  /// Players this close to winning get no help from a bot.
  static const _nearWin = Rules.targetPoints - 2;

  /// Once a turn, when one card short of its next build, the bot offers 1 spare card
  /// for 1 card it misses to every rival who is not about to win.
  OfferTrade? _offer(Game g) {
    if (_easy || _offeredThisTurn(g)) return null;
    final t = _target(g);
    if (t == null) return null;
    final hand = g.players[seat].hand;
    final cost = Rules.cost(t);
    final short = hand.shortfall(cost);
    if (short.total != 1) return null;
    final spare = [
      for (final r in Resource.values)
        if (hand[r] > cost[r]) r,
    ]..sort((x, y) => (hand[y] - cost[y]).compareTo(hand[x] - cost[x]));
    if (spare.isEmpty) return null;
    final want = Resource.values.firstWhere((r) => short[r] > 0);
    final to = [
      for (var i = 0; i < g.playerCount; i++)
        if (i != seat && g.publicPoints(i) < _nearWin && g.players[i].hand.total > 0) i,
    ]..sort((a, b) => g.publicPoints(a).compareTo(g.publicPoints(b)));
    if (to.isEmpty) return null;
    return OfferTrade(seat, to.first, Bag({spare.first: 1}), Bag({want: 1}), also: to.sublist(1));
  }

  /// Whether this bot has already made an offer since its turn began.
  bool _offeredThisTurn(Game g) {
    for (final a in g.history.reversed) {
      if (a is EndTurn || a is PlacePassage) return false;
      if (a is OfferTrade && a.player == seat) return true;
    }
    return false;
  }

  /// Accept a trade if it brings the next build closer, and the other side is not about to win.
  bool _wants(Game g, Offer o) {
    if (g.publicPoints(o.from) >= _nearWin) return false;
    // Hard bots never help someone clearly ahead of them.
    if (_hard && g.publicPoints(o.from) >= g.publicPoints(seat) + 2) return false;
    // Easy bots take any fair swap (as many cards back as they give) they can pay for.
    if (_easy && g.players[seat].hand.covers(o.get) && o.give.total >= o.get.total) return true;
    final t = _target(g);
    if (t == null) return false;
    final hand = g.players[seat].hand;
    if (!hand.covers(o.get)) return false;
    final after = hand.copy()
      ..add(o.give)
      ..subtract(o.get);
    return after.shortfall(Rules.cost(t)).total < hand.shortfall(Rules.cost(t)).total;
  }
}
