/// The rules engine: a match's state, and the checks and effects of every action.
///
/// Deterministic: a match is fully described by its seed, its player names and its list
/// of actions, because every random choice (map, dice, events) comes from one seeded [Rng].
library;

import 'dart:math' as math;

import 'actions.dart';
import 'geometry.dart';
import 'rng.dart';
import 'rules.dart';

class GameConfig {
  GameConfig({required this.seed, required this.names});
  factory GameConfig.fromJson(Map<String, dynamic> j) =>
      GameConfig(seed: (j['seed'] as num).toInt(), names: [for (final n in j['names'] as List<dynamic>) n as String]);

  final int seed;
  final List<String> names;

  Map<String, Object?> toJson() => {'seed': seed, 'names': names};
}

enum Phase { setup, play, over }

/// What a disaster left on a tile: a production pattern that started in [start].
class TileEffect {
  const TileEffect(this.cause, this.pattern, this.start);
  final EventKind cause;
  final Pattern pattern;
  final int start;
}

class Tile {
  Tile(this.hex, this.terrain, this.number);
  final Hex hex;
  final Terrain terrain;
  final int? number;
  TileEffect? effect;

  /// How much this tile's output is multiplied by in [round] (0, 1 or 2).
  int multiplier(int round) {
    final e = effect;
    if (e == null) return 1;
    final i = round - e.start;
    return i >= 0 && i < e.pattern.boxes.length ? e.pattern.boxes[i] : 1;
  }

  /// The effect still running in [round], if any.
  TileEffect? activeEffect(int round) {
    final e = effect;
    if (e == null) return null;
    final i = round - e.start;
    return i >= 0 && i < e.pattern.boxes.length ? e : null;
  }
}

class Building {
  Building(this.owner, {required this.home});
  final int owner;

  /// The first starting Inn. The Reckoning never destroys it.
  final bool home;
  bool guildhall = false;

  /// Guarded by a Storm Ward: the next Reckoning leaves it as it is.
  bool warded = false;
}

/// How long the boards take to play a disaster out (tools/art/board3d/disasters.js and
/// board_fx.dart): bots wait that long before moving on.
Duration disasterPause(EventKind kind) =>
    Duration(milliseconds: kind == EventKind.reckoning ? 6800 : 5200);

/// The next event, announced one round before it strikes.
class Announcement {
  const Announcement(this.kind, this.round, {this.crater});
  final EventKind kind;
  final int round;

  /// Where a Volcano erupts.
  final Hex? crater;

  /// The tiles it hits without the totem: the whole coast for a Flood, the crater and the
  /// tiles around it for a Volcano, none for the Reckoning (which hits buildings).
  List<Hex> get tiles => switch (kind) {
    EventKind.flood => Rules.floodTiles(),
    EventKind.volcano => Rules.volcanoTiles(crater!),
    EventKind.reckoning => const [],
  };

  /// The tiles it hits with the totem standing on [totem]: its usual tiles plus the totem's
  /// tile. The Reckoning ignores the totem.
  List<Hex> tilesWith(Hex? totem) => [
    ...tiles,
    if (totem != null && kind != EventKind.reckoning && !tiles.contains(totem)) totem,
  ];
}

/// A coastal side where ships dock. [resource] is null for a general (3:1) harbour.
class Harbour {
  const Harbour(this.side, this.resource);
  final Edge side;
  final Resource? resource;

  int get rate => resource == null ? Rules.harbourRate : Rules.specialHarbourRate;

  /// The land tile it belongs to.
  Hex land(Map<Hex, Tile> tiles) => tiles.containsKey(side.a) ? side.a : side.b;
}

/// A trade on the table: [from] gives [give] for [get] from [to], who answers it. When it
/// went to several players, those in [waiting] answer after [to] if [to] declines.
class Offer {
  const Offer(this.from, this.to, this.give, this.get, {this.counters = 0, this.waiting = const []});
  final int from, to;
  final Bag give, get;
  final List<int> waiting;

  /// Everyone who may still take it, [to] first.
  List<int> get open => [to, ...waiting];

  /// How many times this trade has been sent back changed (see [Rules.maxCounters]).
  final int counters;

  bool get canCounter => counters < Rules.maxCounters;
}

class PlayerState {
  PlayerState(this.name);
  final String name;
  final Bag hand = Bag();

  /// Lore cards in hand, Ancient Relics included (they stay there and count as points).
  final List<DevCard> cards = [];

  /// The cards bought this turn, which cannot be played until the next one.
  final List<DevCard> fresh = [];

  /// How many of each card this player has played.
  final Map<DevCard, int> played = {};

  /// The names of the Ancient Relics in hand (see [Rules.relicNames]), hidden like the cards.
  final List<String> relics = [];

  /// Corners with a rival's building that this player's Passages may pass, opened by a
  /// Secret Passage.
  final Set<Vertex> secretCorners = {};

  int has(DevCard c) => cards.where((x) => x == c).length;

  /// How many [c] can be played now: those not bought this turn.
  int playable(DevCard c) => has(c) - fresh.where((x) => x == c).length;
}

class Game {
  Game(this.config) : _rng = Rng(config.seed), _deckRng = Rng(config.seed ^ 0x5EED_DEC4) {
    final n = config.names.length;
    if (n < Rules.minPlayers || n > Rules.maxPlayers) {
      throw ArgumentError('${Rules.minPlayers}–${Rules.maxPlayers} players, not $n');
    }
    for (final name in config.names) {
      players.add(PlayerState(name));
    }
    _makeIsland();
    _makeHarbours();
    deck.addAll([
      for (final c in DevCard.values)
        for (var i = 0; i < c.count; i++) c,
    ]);
    _deckRng.shuffle(deck);
    log.add('A new island rises from the sea. ${players[0].name} places first.');
    _stampLog();
  }

  /// Rebuilds a match from its seed, names and actions.
  factory Game.replay(GameConfig config, Iterable<Action> actions) {
    final g = Game(config);
    for (final a in actions) {
      g.apply(a);
    }
    return g;
  }

  final GameConfig config;
  final Rng _rng;

  /// Shuffles and draws the lore deck, apart from [_rng] so the dice stay the same.
  final Rng _deckRng;

  /// The lore cards left to buy; the top is the end of the list.
  final List<DevCard> deck = [];

  /// Who holds each award, if anyone.
  final Map<Award, int> awards = {};

  /// The current player has played a lore card this turn.
  bool cardPlayed = false;

  /// Passages the current player may still build for free this turn (from Masons).
  int freePassages = 0;

  /// Trade offers the current player has made this turn (see [Rules.offersPerTurn]).
  int offersMade = 0;

  /// How many Ancient Relics have been drawn, for their names.
  int relicsDrawn = 0;

  /// Tiles a Tide Turner will make Rich when the announced Flood or Volcano strikes them.
  final Set<Hex> turned = {};

  /// Players whose Storm Harvest pays out when the announced Flood or Volcano strikes.
  final Set<int> harvesting = {};

  final Map<Hex, Tile> tiles = {};
  final Map<Vertex, Building> buildings = {};

  /// Corners where the Reckoning brought an Inn down. Only for drawing: anyone may build there again.
  final Set<Vertex> ruins = {};
  final Map<Edge, int> passages = {};
  final List<Harbour> harbours = [];
  final List<PlayerState> players = [];
  final List<String> log = [];
  final List<Action> history = [];

  Phase phase = Phase.setup;

  /// Setup goes 0, 1, ..., n-1, then back n-1, ..., 0; each step is an Inn then its Passage.
  int setupStep = 0;

  /// The starting Inn that still needs its Passage.
  Vertex? setupInn;

  int round = 0;
  int current = 0;
  bool rolled = false;
  (int, int)? dice;
  final Set<Vertex> expeditionsUsed = {};

  /// The tile the totem stands on; null until the first 7.
  Hex? totem;

  /// The current player rolled a 7 and must move the totem before anything else.
  bool placingTotem = false;

  /// Where the totem stood when the most recent disaster struck, for the UI.
  Hex? lastTotem;

  Announcement? next;
  int eventsSinceReckoning = 0;
  bool hadReckoning = false;

  /// The most recent event that struck, for the UI.
  Announcement? lastEvent;

  /// The disaster that the last move set off (it ended a round, and the new round began with
  /// it), or null: the boards play it out, and bots wait for that to finish.
  Announcement? get justStruck {
    final e = lastEvent;
    return e != null && e.round == round && current == 0 && !rolled && history.lastOrNull is EndTurn ? e : null;
  }

  Offer? offer;
  int? winner;

  /// Players who have reached [Rules.targetPoints], in the order they got there. Once anyone
  /// has, this is the last round: it is played out so everyone has had the same number of
  /// turns, and the game ends when it does.
  final List<int> reached = [];

  /// Someone has reached the target: this round is the last one.
  bool get finalRound => phase == Phase.play && reached.isNotEmpty;

  int get playerCount => players.length;
  bool get isOver => phase == Phase.over;

  /// Whose move it is: during setup the snake order, then the current player
  /// (or the player answering a trade offer, if there is one).
  int get actor {
    if (phase == Phase.setup) return setupOrder[setupStep];
    if (discarding.isNotEmpty) return discarding.first;
    return offer?.to ?? current;
  }

  /// After a 7: the players who still must discard, in turn order, and how many each owes.
  final List<int> discarding = [];
  final Map<int, int> discardOwed = {};

  /// How many Floods and Volcanoes have been announced: the next is the rarer one so far.
  int floods = 0, volcanoes = 0;

  List<int> get setupOrder => [for (var i = playerCount - 1; i >= 0; i--) i, for (var i = 0; i < playerCount; i++) i];

  // ---- Queries ------------------------------------------------------------------------------

  bool onIsland(Vertex v) => v.hexes.any(tiles.containsKey);
  bool edgeOnIsland(Edge e) => tiles.containsKey(e.a) || tiles.containsKey(e.b);

  /// Every building spot and every passage spot on the island.
  late final List<Vertex> allVertices = {for (final t in tiles.keys) ...t.corners}.toList()..sort();
  late final List<Edge> allEdges = {for (final t in tiles.keys) ...t.sides}.toList()..sort();

  int inns(int p) => buildings.values.where((b) => b.owner == p && !b.guildhall).length;
  int guildhalls(int p) => buildings.values.where((b) => b.owner == p && b.guildhall).length;
  int passageCount(int p) => passages.values.where((o) => o == p).length;

  /// Everything [p] scores, hidden Ancient Relics included.
  int points(int p) => publicPoints(p) + players[p].has(DevCard.relic);

  /// What everyone can see [p] has: buildings and awards, without hidden Relics.
  int publicPoints(int p) =>
      inns(p) * Rules.innPoints +
      guildhalls(p) * Rules.guildhallPoints +
      awards.values.where((h) => h == p).length * Rules.awardPoints;

  /// The longest unbroken line of [p]'s Passages. A rival's building on a corner cuts it.
  int longestPassage(int p) {
    // Every unbroken line is tried, from both ends of every Passage. The network is first
    // numbered (corners and Passages by index), as this runs after every move: walking the
    // board's own corners and sides works out each side's ends again at every step.
    final mine = [
      for (final MapEntry(key: e, value: o) in passages.entries)
        if (o == p) e,
    ];
    final corner = <Vertex, int>{};
    final ends = [
      for (final e in mine) [for (final v in e.ends) corner.putIfAbsent(v, () => corner.length)],
    ];
    final meeting = [for (var i = 0; i < corner.length; i++) <int>[]];
    for (var i = 0; i < ends.length; i++) {
      for (final v in ends[i]) {
        meeting[v].add(i);
      }
    }
    final blocked = List.filled(corner.length, false);
    for (final MapEntry(key: v, value: i) in corner.entries) {
      final b = buildings[v];
      blocked[i] = b != null && b.owner != p;
    }
    final used = List.filled(mine.length, false);
    int walk(int at) {
      if (blocked[at]) return 0;
      var best = 0;
      for (final i in meeting[at]) {
        if (used[i]) continue;
        used[i] = true;
        best = math.max(best, 1 + walk(ends[i][0] == at ? ends[i][1] : ends[i][0]));
        used[i] = false;
      }
      return best;
    }

    var best = 0;
    for (var i = 0; i < mine.length; i++) {
      used[i] = true;
      for (final v in ends[i]) {
        best = math.max(best, 1 + walk(v));
      }
      used[i] = false;
    }
    return best;
  }

  /// The Storm and Spirit cards [p] has played: what the Island Warden counts.
  int wardenScore(int p) => [
    for (final MapEntry(key: c, value: n) in players[p].played.entries)
      if (c.forWarden) n,
  ].fold(0, (a, b) => a + b);

  int awardScore(Award a, int p) => switch (a) {
    Award.passage => longestPassage(p),
    Award.warden => wardenScore(p),
  };

  int awardMin(Award a) => switch (a) {
    Award.passage => Rules.greatPassageMin,
    Award.warden => Rules.wardenMin,
  };

  /// Free, on the island, and no building on a neighbouring corner.
  bool spotFree(Vertex v) =>
      onIsland(v) && !buildings.containsKey(v) && v.neighbors.every((n) => !buildings.containsKey(n));

  bool touchesOwnPassage(Vertex v, int p) => v.edges.any((e) => passages[e] == p);

  /// Where [p] may build an Inn now (ignoring cost).
  List<Vertex> innSpots(int p) => [
    for (final v in allVertices)
      if (spotFree(v) && touchesOwnPassage(v, p)) v,
  ];

  /// A Passage must continue [p]'s network: from their building, or from their Passage
  /// through a corner no rival building blocks.
  bool passageConnects(Edge e, int p) {
    for (final end in e.ends) {
      final b = buildings[end];
      if (b != null && b.owner == p) return true;
      if (b != null && !players[p].secretCorners.contains(end)) continue;
      if (end.edges.any((o) => o != e && passages[o] == p)) return true;
    }
    return false;
  }

  /// Like [passageConnects], but a rival's building does not block: where a Secret Passage may go.
  bool secretConnects(Edge e, int p) {
    for (final end in e.ends) {
      if (buildings[end]?.owner == p) return true;
      if (end.edges.any((o) => o != e && passages[o] == p)) return true;
    }
    return false;
  }

  /// Where [p] may dig a Secret Passage.
  List<Edge> secretSpots(int p) => [
    for (final e in allEdges)
      if (!passages.containsKey(e) && secretConnects(e, p)) e,
  ];

  /// Where Rise from Ash may build [p] an Inn: anywhere an Inn could go, and on any free corner
  /// where the Reckoning brought a building down.
  List<Vertex> riseSpots(int p) => [
    for (final v in allVertices)
      if (spotFree(v) && (touchesOwnPassage(v, p) || ruins.contains(v))) v,
  ];

  /// Where a Hidden Cove of [p]'s may be founded: a coast side with no harbour, by one of
  /// [p]'s buildings.
  List<Edge> coveSides(int p) {
    final taken = {for (final h in harbours) h.side};
    return [
      for (final e in coastSides)
        if (!taken.contains(e) && e.ends.any((v) => buildings[v]?.owner == p)) e,
    ];
  }

  /// Where an Earthshaker may move the announced Volcano's crater: a land tile next to it.
  List<Hex> craterMoves() {
    final n = next;
    if (n == null || n.kind != EventKind.volcano) return const [];
    return [
      for (final h in n.crater!.neighbors)
        if (tiles.containsKey(h)) h,
    ];
  }

  /// The tiles a Tide Turner may turn: resource tiles the announced disaster will hit, not
  /// turned already.
  List<Hex> turnableTiles() => [
    for (final h in nextTiles)
      if (tiles[h]?.terrain.resource != null && !turned.contains(h)) h,
  ];

  List<Edge> passageSpots(int p) => [
    for (final e in allEdges)
      if (!passages.containsKey(e) && passageConnects(e, p)) e,
  ];

  /// The resource tiles around [at] that its Guildhall can send an Expedition to.
  List<Hex> expeditionTiles(Vertex at) => [
    for (final h in at.hexes)
      if (tiles[h]?.terrain.resource != null) h,
  ];

  /// What an Expedition to [tile] brings back this round: the tile's current output
  /// (nothing while a disaster stops it, double while it is rich).
  int expeditionYield(Hex tile) => tiles[tile]?.terrain.resource == null ? 0 : tiles[tile]!.multiplier(round);

  /// The harbours [p] can use: those with one of [p]'s buildings on a corner.
  List<Harbour> harboursOf(int p) => [
    for (final h in harbours)
      if (h.side.ends.any((v) => buildings[v]?.owner == p)) h,
  ];

  /// How many of [r] [p] pays the bank for 1 of another resource.
  int tradeRate(int p, Resource r) {
    var rate = Rules.bankRate;
    for (final h in harboursOf(p)) {
      if (h.resource == null || h.resource == r) rate = math.min(rate, h.rate);
    }
    return rate;
  }

  /// The tiles the announced event will hit if it struck now.
  List<Hex> get nextTiles => next?.tilesWith(totem) ?? const [];

  /// The rivals [p] could take a resource from by moving the totem to [tile]: those with a
  /// building on one of its corners and something in hand.
  List<int> totemVictims(Hex tile, int p) {
    final who = <int>{
      for (final v in tile.corners)
        if (buildings[v] case final b? when b.owner != p && players[b.owner].hand.total > 0) b.owner,
    };
    return who.toList()..sort();
  }

  // ---- Validation ---------------------------------------------------------------------------

  /// Why [a] is not allowed now, or null if it is. With [anyTarget], a lore card is checked
  /// without its target (corner, tile, side or resources): only that it has one to pick from.
  String? validate(Action a, {bool anyTarget = false}) {
    if (isOver) return 'The game is over.';
    if (a.player < 0 || a.player >= playerCount) return 'No such player.';
    final p = a.player;
    final hand = players[p].hand;

    if (phase == Phase.setup) {
      if (p != actor) return 'It is not your move.';
      switch (a) {
        case PlaceInn(:final at):
          if (setupInn != null) return 'Place the Passage for your Inn first.';
          if (!spotFree(at)) return 'Inns need a free corner with no building next to it.';
          return null;
        case PlacePassage(:final at):
          final b = setupInn;
          if (b == null) return 'Place an Inn first.';
          if (!b.edges.contains(at)) return 'The Passage must touch the Inn you just placed.';
          if (!edgeOnIsland(at) || passages.containsKey(at)) return 'That side is taken.';
          return null;
        default:
          return 'First place your starting Inn and Passage.';
      }
    }

    // After a 7, those over the hand limit discard first, one after another.
    if (discarding.isNotEmpty) {
      if (p != discarding.first) return 'Waiting for ${players[discarding.first].name} to discard.';
      if (a is! Discard) return 'Discard half your cards first.';
      if (!a.cards.isValid) return 'Those are not cards.';
      final owed = discardOwed[p]!;
      if (a.cards.total != owed) return 'Discard exactly $owed cards.';
      if (!hand.covers(a.cards)) return 'You do not have those cards.';
      return null;
    }
    if (a is Discard) return 'Nobody needs to discard now.';

    // An open offer waits for its answer (or a counter-offer); the player who made it may withdraw it.
    if (offer case final o?) {
      if (p == o.to) {
        return switch (a) {
          AnswerOffer() => _validateAnswer(o, a),
          CounterOffer() => _validateCounter(o, a),
          _ => 'Answer the trade offer first.',
        };
      }
      if (p == o.from) return a is CancelOffer ? null : 'Waiting for an answer to your offer.';
      return 'It is not your move.';
    }
    if (p != current) return 'It is not your move.';

    if (placingTotem && a is! PlaceTotem) return 'Move the totem first.';
    if (!rolled && a is! Roll && a is! PlaceTotem && !(a is PlayCard && a.card == DevCard.totem)) {
      return 'Roll the dice first.';
    }
    switch (a) {
      case Roll():
        return rolled ? 'You have already rolled.' : null;
      case PlaceTotem(:final tile, :final from):
        if (!placingTotem) return 'The totem moves only on a 7 or a Totem Call.';
        if (!tiles.containsKey(tile)) return 'Put the totem on a land tile.';
        if (tile == totem) return 'The totem must move to a different tile.';
        final victims = totemVictims(tile, p);
        if (from == null) return victims.isEmpty ? null : 'Pick who to take a resource from.';
        if (!victims.contains(from)) {
          return 'You can only take from a rival with a building on that tile and something in hand.';
        }
        return null;
      case Expedition(:final at, :final tile):
        final b = buildings[at];
        if (b == null || b.owner != p || !b.guildhall) return 'Expeditions leave from your Guildhalls.';
        if (expeditionsUsed.contains(at)) return 'That Guildhall has already sent its Expedition this turn.';
        if (!at.hexes.contains(tile) || tiles[tile]?.terrain.resource == null) {
          return 'Pick a resource tile next to the Guildhall.';
        }
        return null;
      case BuildPassage(:final at):
        if (passageCount(p) >= Rules.maxPassages) return 'You have no Passages left.';
        if (!edgeOnIsland(at) || passages.containsKey(at)) return 'That side is taken.';
        if (!passageConnects(at, p)) return 'A Passage must connect to your buildings or Passages.';
        return freePassages > 0 ? null : _afford(hand, BuildKind.passage);
      case BuildInn(:final at):
        if (inns(p) >= Rules.maxInns) return 'You have no Inns left.';
        if (!spotFree(at)) return 'Inns need a free corner with no building next to it.';
        if (!touchesOwnPassage(at, p)) return 'An Inn must touch one of your Passages.';
        return _afford(hand, BuildKind.inn);
      case BuildGuildhall(:final at):
        final b = buildings[at];
        if (b == null || b.owner != p || b.guildhall) return 'Guildhalls upgrade one of your Inns.';
        if (guildhalls(p) >= Rules.maxGuildhalls) return 'You have no Guildhalls left.';
        return _afford(hand, BuildKind.guildhall);
      case BankTrade(:final give, :final get):
        if (give == get) return 'Trade for a different resource.';
        final rate = tradeRate(p, give);
        if (hand[give] < rate) return 'The bank takes $rate ${give.label}.';
        return null;
      case OfferTrade(:final everyone, :final give, :final get):
        if (offersMade >= Rules.offersPerTurn) return 'Only ${Rules.offersPerTurn} trade offers a turn.';
        if (everyone.any((to) => to == p || to < 0 || to >= playerCount)) return 'Offer to other players.';
        if (everyone.toSet().length != everyone.length) return 'Pick each player once.';
        if (!give.isValid || !get.isValid) return 'An offer cannot hold less than nothing.';
        if (give.isEmpty && get.isEmpty) return 'An offer needs something in it.';
        if (!hand.covers(give)) return 'You do not have what you are offering.';
        return null;
      case BuyCard():
        if (deck.isEmpty) return 'The lore deck is empty.';
        return hand.covers(Rules.cardCost) ? null : 'You need ${hand.shortfall(Rules.cardCost)} more.';
      case PlayCard():
        return _validateCard(a, anyTarget);
      case CancelOffer():
        return 'There is no offer to cancel.';
      case EndTurn():
        return null;
      case AnswerOffer():
        return 'There is no offer to answer.';
      case CounterOffer():
        return 'There is no offer to counter.';
      case PlaceInn() || PlacePassage():
        return 'Setup is over.';
      case Discard():
        return 'Nobody needs to discard now.';
    }
  }

  String? _afford(Bag hand, BuildKind k) =>
      hand.covers(Rules.cost(k)) ? null : 'You need ${hand.shortfall(Rules.cost(k))} more.';

  String? _validateCard(PlayCard a, bool anyTarget) {
    final p = a.player;
    final me = players[p];
    final c = a.card;
    if (c == DevCard.relic) return 'An Ancient Relic counts by itself: it is never played.';
    if (me.has(c) == 0) return 'You have no ${c.label}.';
    if (me.playable(c) == 0) return 'A card bought this turn can be played from your next turn.';
    if (cardPlayed) return 'Only one lore card a turn.';
    switch (c) {
      case DevCard.ward when anyTarget:
        final ok = buildings.values.any((b) => b.owner == p && (!b.home || b.guildhall) && !b.warded);
        return ok ? null : 'You have no building to guard yet (your Home Inn is safe already).';
      case (DevCard.bounty || DevCard.tribute) when anyTarget:
        return null;
      case DevCard.ward:
        final b = a.at == null ? null : buildings[a.at];
        if (b == null || b.owner != p) return 'Pick one of your buildings to guard.';
        // a Home Inn never falls, but a Home raised to a Guildhall would crumble: guard that
        if (b.home && !b.guildhall) return 'Your Home Inn already stands through any Reckoning.';
        if (b.warded) return 'That building is already guarded.';
        return null;
      case DevCard.masons:
        if (passageCount(p) >= Rules.maxPassages) return 'You have no Passages left.';
        if (passageSpots(p).isEmpty) return 'There is nowhere to build a Passage.';
        return null;
      case DevCard.bounty:
        return a.picks.length == Rules.bountyTake ? null : 'Pick ${Rules.bountyTake} resources.';
      case DevCard.tribute:
        return a.picks.length == 1 ? null : 'Name one resource.';
      case DevCard.totem || DevCard.relic:
        return null;
      case DevCard.earthshaker:
        if (next?.kind != EventKind.volcano) return 'Play it while a Volcano is announced.';
        if (anyTarget) return null;
        return craterMoves().contains(a.tile) ? null : 'Move the crater to a tile next to it.';
      case DevCard.tideTurner:
        if (next == null || next!.kind == EventKind.reckoning) return 'Play it while a Flood or Volcano is announced.';
        if (turnableTiles().isEmpty) return 'Every tile it will hit is turned already.';
        if (anyTarget) return null;
        return turnableTiles().contains(a.tile) ? null : 'Pick a resource tile the disaster will hit.';
      case DevCard.stormHarvest:
        if (next == null || next!.kind == EventKind.reckoning) return 'Play it while a Flood or Volcano is announced.';
        if (harvesting.contains(p)) return 'Your Storm Harvest is already waiting for this one.';
        return null;
      case DevCard.riseFromAsh:
        if (inns(p) >= Rules.maxInns) return 'You have no Inns left.';
        if (riseSpots(p).isEmpty) return 'There is no free corner for an Inn.';
        if (anyTarget) return null;
        return riseSpots(p).contains(a.at) ? null : 'Pick a free corner by your Passages or a ruin.';
      case DevCard.secretPassage:
        if (passageCount(p) >= Rules.maxPassages) return 'You have no Passages left.';
        if (secretSpots(p).isEmpty) return 'There is nowhere to build a Passage.';
        if (anyTarget) return null;
        return secretSpots(p).contains(a.side) ? null : 'Pick a side next to your Passages or buildings.';
      case DevCard.hiddenCove:
        if (coveSides(p).isEmpty) return 'You need a building on a coast side with no harbour.';
        if (anyTarget) return null;
        if (a.picks.length != 1) return 'Name the harbour\'s resource.';
        return coveSides(p).contains(a.side) ? null : 'Pick a free coast side by one of your buildings.';
    }
  }

  String? _validateCounter(Offer o, CounterOffer a) {
    if (!o.canCounter) return 'No more counter-offers on this trade: accept or decline it.';
    if (!a.give.isValid || !a.get.isValid) return 'An offer cannot hold less than nothing.';
    if (a.give.isEmpty && a.get.isEmpty) return 'A counter-offer needs something in it.';
    if (!players[a.player].hand.covers(a.give)) return 'You do not have what you are offering.';
    return null;
  }

  String? _validateAnswer(Offer o, AnswerOffer a) {
    if (!a.accept) return null;
    if (!players[o.from].hand.covers(o.give)) return 'They no longer have what they offered.';
    if (!players[o.to].hand.covers(o.get)) return 'You do not have what they ask for.';
    return null;
  }

  // ---- Applying -----------------------------------------------------------------------------

  void apply(Action a) {
    final error = validate(a);
    if (error != null) throw StateError(error);
    history.add(a);
    final p = a.player;
    final me = players[p];
    switch (a) {
      case PlaceInn(:final at):
        final home = setupStep < playerCount;
        buildings[at] = Building(p, home: home);
        ruins.remove(at);
        setupInn = at;
        log.add('${me.name} places ${home ? 'their Home Inn' : 'an Inn'}.');
        if (!home) {
          // The second starting Inn brings 1 of each resource around it.
          final got = Bag();
          for (final h in at.hexes) {
            final r = tiles[h]?.terrain.resource;
            if (r != null) got[r] = got[r] + 1;
          }
          me.hand.add(got);
          if (!got.isEmpty) log.add('${me.name} starts with $got.');
        }
      case PlacePassage(:final at):
        passages[at] = p;
        setupInn = null;
        setupStep++;
        if (setupStep == setupOrder.length) {
          phase = Phase.play;
          round = 1;
          current = 0;
          log.add('The settlers are ashore. Round 1 begins.');
          _startRound();
        }
      case Roll():
        _roll();
      case PlaceTotem(:final tile, :final from):
        totem = tile;
        placingTotem = false;
        log.add('${me.name} moves the totem to the ${_place(tile)}.');
        if (from != null) {
          final victim = players[from].hand;
          for (var i = 0; i < Rules.totemSteal && victim.total > 0; i++) {
            var x = _rng.nextInt(victim.total);
            for (final r in Resource.values) {
              x -= victim[r];
              if (x < 0) {
                victim[r] = victim[r] - 1;
                me.hand[r] = me.hand[r] + 1;
                break;
              }
            }
          }
          log.add('${me.name} takes a resource from ${players[from].name}.');
        }
      case Expedition(:final at, :final tile):
        final r = tiles[tile]!.terrain.resource!;
        final n = expeditionYield(tile);
        me.hand[r] = me.hand[r] + n;
        expeditionsUsed.add(at);
        log.add(
          n == 0
              ? '${me.name}\'s Expedition to the ${tiles[tile]!.terrain.label} comes back empty-handed.'
              : '${me.name}\'s Expedition brings back $n ${r.label}.',
        );
      case BuildPassage(:final at):
        if (freePassages > 0) {
          freePassages--;
        } else {
          me.hand.subtract(Rules.cost(BuildKind.passage));
        }
        passages[at] = p;
        log.add('${me.name} builds a Passage.');
      case BuildInn(:final at):
        me.hand.subtract(Rules.cost(BuildKind.inn));
        buildings[at] = Building(p, home: false);
        ruins.remove(at);
        log.add('${me.name} builds an Inn.');
      case BuildGuildhall(:final at):
        me.hand.subtract(Rules.cost(BuildKind.guildhall));
        buildings[at]!.guildhall = true;
        log.add('${me.name} raises a Guildhall.');
      case BankTrade(:final give, :final get):
        final rate = tradeRate(p, give);
        me.hand[give] = me.hand[give] - rate;
        me.hand[get] = me.hand[get] + 1;
        log.add(
          '${me.name} trades $rate ${give.label} for 1 ${get.label}'
          '${rate < Rules.bankRate ? ' at a harbour' : ' with the bank'}.',
        );
      case OfferTrade(:final to, :final also, :final everyone, :final give, :final get):
        offer = Offer(p, to, give.copy(), get.copy(), waiting: List.of(also));
        offersMade++;
        log.add('${me.name} offers ${everyone.map((i) => players[i].name).join(', ')} $give for $get.');
      case Discard(:final cards):
        me.hand.subtract(cards);
        discarding.removeAt(0);
        discardOwed.remove(p);
        log.add('${me.name} discards $cards.');
      case AnswerOffer(:final accept):
        final o = offer!;
        // A decline passes the offer to the next player it went to, if any.
        offer = !accept && o.waiting.isNotEmpty
            ? Offer(o.from, o.waiting.first, o.give, o.get, counters: o.counters, waiting: o.waiting.sublist(1))
            : null;
        final from = players[o.from];
        if (accept) {
          from.hand.subtract(o.give);
          me.hand.add(o.give);
          me.hand.subtract(o.get);
          from.hand.add(o.get);
          log.add('${me.name} accepts: ${from.name} gives ${o.give} for ${o.get}.');
        } else {
          log.add('${me.name} declines ${from.name}\'s offer.');
        }
      case CounterOffer(:final give, :final get):
        final o = offer!;
        offer = Offer(p, o.from, give.copy(), get.copy(), counters: o.counters + 1);
        log.add('${me.name} counters: offers ${players[o.from].name} $give for $get.');
      case BuyCard():
        me.hand.subtract(Rules.cardCost);
        final c = deck.removeLast();
        me.cards.add(c);
        if (c == DevCard.relic) me.relics.add(Rules.relicNames[relicsDrawn++ % Rules.relicNames.length]);
        me.fresh.add(c);
        log.add('${me.name} buys a lore card.');
      case PlayCard():
        _playCard(a);
      case CancelOffer():
        offer = null;
      case EndTurn():
        _endTurn();
    }
    if (phase == Phase.play) {
      _updateAwards();
      _noteReached();
    }
    _stampLog();
  }

  /// The round each line of [log] was written in (0 for setup), for the chronicle.
  final List<int> logRounds = [];

  void _stampLog() {
    while (logRounds.length < log.length) {
      logRounds.add(phase == Phase.setup ? 0 : round);
    }
  }

  void _playCard(PlayCard a) {
    final p = a.player;
    final me = players[p];
    me.cards.remove(a.card);
    me.played[a.card] = (me.played[a.card] ?? 0) + 1;
    cardPlayed = true;
    switch (a.card) {
      case DevCard.totem:
        placingTotem = true;
        log.add('${me.name} plays a Totem Call and moves the totem.');
      case DevCard.ward:
        buildings[a.at!]!.warded = true;
        log.add('${me.name} plays a Storm Ward to guard ${buildings[a.at!]!.guildhall ? 'a Guildhall' : 'an Inn'}.');
      case DevCard.masons:
        freePassages = math.min(Rules.masonsPassages, Rules.maxPassages - passageCount(p));
        log.add('${me.name} plays Masons: $freePassages free Passage${freePassages == 1 ? '' : 's'}.');
      case DevCard.bounty:
        final got = Bag();
        for (final r in a.picks) {
          got[r] = got[r] + 1;
        }
        me.hand.add(got);
        log.add('${me.name} plays a Bounty and takes $got.');
      case DevCard.tribute:
        final r = a.picks.single;
        var n = 0;
        for (var i = 0; i < playerCount; i++) {
          if (i == p) continue;
          n += players[i].hand[r];
          players[i].hand[r] = 0;
        }
        me.hand[r] = me.hand[r] + n;
        log.add('${me.name} plays a Tribute: every rival hands over their ${r.label} ($n in all).');
      case DevCard.relic:
        break;
      case DevCard.earthshaker:
        final from = next!.crater!;
        next = Announcement(EventKind.volcano, next!.round, crater: a.tile);
        log.add(
          '${me.name} plays an Earthshaker: the crater moves from the ${_place(from)} to the ${_place(a.tile!)}.',
        );
      case DevCard.tideTurner:
        turned.add(a.tile!);
        log.add(
          '${me.name} plays a Tide Turner: the ${_place(a.tile!)} will turn Rich when the ${next!.kind.label} strikes.',
        );
      case DevCard.stormHarvest:
        harvesting.add(p);
        log.add('${me.name} plays a Storm Harvest, waiting for the ${next!.kind.label}.');
      case DevCard.riseFromAsh:
        final onRuin = ruins.contains(a.at) && !touchesOwnPassage(a.at!, p);
        buildings[a.at!] = Building(p, home: false);
        ruins.remove(a.at);
        log.add('${me.name} plays Rise from Ash: a free Inn${onRuin ? ' rises from the ruins' : ''}.');
      case DevCard.secretPassage:
        final e = a.side!;
        passages[e] = p;
        for (final end in e.ends) {
          final b = buildings[end];
          if (b != null && b.owner != p) me.secretCorners.add(end);
        }
        log.add('${me.name} plays a Secret Passage and digs a Passage for free.');
      case DevCard.hiddenCove:
        final r = a.picks.single;
        harbours.add(Harbour(a.side!, r));
        log.add('${me.name} plays a Hidden Cove: a new ${r.label} harbour, 2 for 1.');
    }
  }

  /// Gives each award to whoever has earned it. The holder keeps it on a tie; when nobody
  /// clearly leads and the holder lost the lead, nobody holds it.
  void _updateAwards() {
    for (final a in Award.values) {
      final scores = [for (var p = 0; p < playerCount; p++) awardScore(a, p)];
      final best = scores.reduce(math.max);
      final holder = awards[a];
      if (best < awardMin(a)) {
        if (holder != null) {
          awards.remove(a);
          log.add('${players[holder].name} loses the ${a.label}.');
        }
        continue;
      }
      if (holder != null && scores[holder] == best) continue;
      final leaders = [
        for (var p = 0; p < playerCount; p++)
          if (scores[p] == best) p,
      ];
      if (leaders.length == 1) {
        awards[a] = leaders.single;
        log.add('${players[leaders.single].name} takes the ${a.label}.');
      } else if (holder != null) {
        awards.remove(a);
        log.add('${players[holder].name} loses the ${a.label}.');
      }
    }
  }

  void _roll() {
    var d1 = _rng.nextInt(6) + 1, d2 = _rng.nextInt(6) + 1;
    // a 7 is a little rarer than fair dice make it: some 7s are thrown again, once
    if (d1 + d2 == 7 && _rng.chance(Rules.sevenRethrowPercent)) {
      d1 = _rng.nextInt(6) + 1;
      d2 = _rng.nextInt(6) + 1;
    }
    dice = (d1, d2);
    rolled = true;
    final sum = d1 + d2;
    final who = players[current].name;
    if (sum == 7) {
      placingTotem = true;
      log.add('$who rolls 7: nothing grows this time. $who moves the totem.');
      // Catan's robber rule: everyone over the hand limit gives up half their cards first.
      for (var k = 0; k < playerCount; k++) {
        final i = (current + k) % playerCount;
        final n = players[i].hand.total;
        if (n > Rules.handLimit) {
          discarding.add(i);
          discardOwed[i] = n ~/ 2;
          log.add('${players[i].name} holds $n cards and must discard ${n ~/ 2}.');
        }
      }
      return;
    }
    log.add('$who rolls $sum.');
    final gains = production(sum);
    for (var i = 0; i < playerCount; i++) {
      if (gains[i].isEmpty) continue;
      players[i].hand.add(gains[i]);
      log.add('${players[i].name} gets ${gains[i]}.');
    }
  }

  /// What each player would get if [sum] were rolled this round: 1 per Inn and 2 per
  /// Guildhall on a corner of each tile with that number, times the tile's disaster pattern.
  List<Bag> production(int sum) {
    final gains = [for (var i = 0; i < playerCount; i++) Bag()];
    for (final t in tiles.values) {
      final r = t.terrain.resource;
      if (t.number != sum || r == null) continue;
      final m = t.multiplier(round);
      for (final v in t.hex.corners) {
        final b = buildings[v];
        if (b == null) continue;
        final g = gains[b.owner];
        g[r] = g[r] + (b.guildhall ? 2 : 1) * m;
      }
    }
    return gains;
  }

  void _endTurn() {
    players[current].fresh.clear();
    cardPlayed = false;
    freePassages = 0;
    offersMade = 0;
    rolled = false;
    dice = null;
    expeditionsUsed.clear();
    current = (current + 1) % playerCount;
    if (current == 0) {
      if (_endIfDecided()) return;
      round++;
      _startRound();
    }
  }

  /// Notes anyone who has just reached the target. The first one starts the final round.
  void _noteReached() {
    for (var k = 0; k < playerCount; k++) {
      final p = (current + k) % playerCount;
      if (reached.contains(p) || points(p) < Rules.targetPoints) continue;
      reached.add(p);
      log.add(
        reached.length == 1
            ? '${players[p].name} reaches ${points(p)} points! FINAL ROUND: '
                  '${current == playerCount - 1 ? 'the round is complete.' : 'the round is played out so everyone gets the same number of turns.'}'
            : '${players[p].name} reaches ${points(p)} points too!',
      );
    }
  }

  /// At the end of a round: if anyone stands at the target, the game ends and the highest score
  /// wins (on a tie, whoever got there first).
  bool _endIfDecided() {
    final best = [for (var p = 0; p < playerCount; p++) points(p)].reduce(math.max);
    if (best < Rules.targetPoints) {
      if (reached.isNotEmpty) log.add('Nobody holds ${Rules.targetPoints} points any more: the game goes on.');
      reached.clear();
      return false;
    }
    final top = [
      for (var p = 0; p < playerCount; p++)
        if (points(p) == best) p,
    ]..sort((a, b) => _reachedOrder(a).compareTo(_reachedOrder(b)));
    winner = top.first;
    phase = Phase.over;
    log.add(
      '${players[winner!].name} wins with $best points!'
      '${top.length > 1 ? ' (Tied, but got there first.)' : ''}',
    );
    return true;
  }

  int _reachedOrder(int p) {
    final i = reached.indexOf(p);
    return i < 0 ? 1 << 20 : i;
  }

  // ---- Events -------------------------------------------------------------------------------

  void _startRound() {
    if (Rules.isEventRound(round) && next?.round == round) _strike(next!);
    if (Rules.isWarningRound(round)) _announce(round + 1);
  }

  void _announce(int strikeRound) {
    final chance = Rules.reckoningChance(eventsSinceReckoning: eventsSinceReckoning, hadReckoning: hadReckoning);
    final EventKind kind;
    if (_rng.nextInt(100) < chance) {
      kind = EventKind.reckoning;
    } else {
      // Floods and Volcanoes take turns being likelier: the one announced less so far comes
      // next, and a tie is a coin toss, so a match always sees both.
      kind = floods < volcanoes
          ? EventKind.flood
          : volcanoes < floods
          ? EventKind.volcano
          : (_rng.nextBool() ? EventKind.flood : EventKind.volcano);
      if (kind == EventKind.flood) {
        floods++;
      } else {
        volcanoes++;
      }
    }
    final crater = kind == EventKind.volcano ? _pickCrater() : null;
    next = Announcement(kind, strikeRound, crater: crater);
    log.add(switch (kind) {
      EventKind.flood => 'Warning: next round a Flood will cover the whole coast, and the totem\'s tile.',
      EventKind.volcano =>
        'Warning: next round a Volcano erupts on the ${_place(crater!)}, and hits the totem\'s tile.',
      EventKind.reckoning => 'Warning: THE RECKONING strikes next round. Only Guildhalls and Home Inns will stand.',
    });
  }

  /// A tile's name as players see it, like "Forest 8" or "Desert".
  String _place(Hex h) {
    final t = tiles[h]!;
    return t.number == null ? t.terrain.label : '${t.terrain.label} ${t.number}';
  }

  Hex _pickCrater() {
    final land = tiles.keys.toList()..sort();
    final weights = [for (final h in land) Rules.volcanoWeightByRing[h.ring]];
    var x = _rng.nextInt(weights.fold(0, (a, b) => a + b));
    for (var i = 0; i < land.length; i++) {
      x -= weights[i];
      if (x < 0) return land[i];
    }
    return land.last;
  }

  void _strike(Announcement e) {
    next = null;
    lastEvent = e;
    final turnedNow = Set.of(turned), harvestNow = Set.of(harvesting);
    turned.clear();
    harvesting.clear();
    if (e.kind == EventKind.reckoning) {
      eventsSinceReckoning = 0;
      hadReckoning = true;
      var fell = 0, cracked = 0, guarded = 0;
      for (final v in buildings.keys.toList()) {
        final b = buildings[v]!;
        if (b.warded) {
          b.warded = false; // the Ward holds, and is spent
          guarded++;
        } else if (b.guildhall) {
          b.guildhall = false; // drops to an Inn, and survives
          cracked++;
        } else if (!b.home) {
          buildings.remove(v);
          ruins.add(v);
          fell++;
        }
      }
      log.add(
        'THE RECKONING: $cracked Guildhalls crumble to Inns, $fell Inns are destroyed.'
        '${guarded > 0 ? ' $guarded guarded building${guarded == 1 ? '' : 's'} stand${guarded == 1 ? 's' : ''} untouched.' : ''}',
      );
      return;
    }
    eventsSinceReckoning++;
    lastTotem = totem;
    final effects = Rules.effects[e.kind]!;
    final hit = e.tilesWith(totem);
    for (final h in hit) {
      final t = tiles[h];
      final r = t?.terrain.resource;
      if (t == null || r == null) continue;
      t.effect = TileEffect(e.kind, turnedNow.contains(h) ? Pattern.rich : effects[r]!, round);
    }
    final t = totem;
    final alsoTotem = t != null && !e.tiles.contains(t) ? ' The totem draws it to the ${_place(t)} too.' : '';
    log.add(
      e.kind == EventKind.flood
          ? 'The Flood strikes the whole coast.$alsoTotem'
          : 'The Volcano erupts on the ${_place(e.crater!)}, burying the tiles around it.$alsoTotem',
    );
    for (final h in turnedNow) {
      if (hit.contains(h)) log.add('The Tide Turner holds: the ${_place(h)} turns Rich.');
    }
    // Storm Harvests: 1 of a hit tile's resource per Inn on it, 2 per Guildhall
    for (final p in harvestNow.toList()..sort()) {
      final got = Bag();
      for (final h in [...hit]..sort()) {
        final r = tiles[h]?.terrain.resource;
        if (r == null) continue;
        for (final v in h.corners) {
          final b = buildings[v];
          if (b == null || b.owner != p) continue;
          final n = math.min(b.guildhall ? 2 : 1, Rules.harvestCap - got.total);
          if (n > 0) got[r] = got[r] + n;
        }
      }
      players[p].hand.add(got);
      log.add(
        got.isEmpty
            ? '${players[p].name}\'s Storm Harvest finds nothing to gather.'
            : '${players[p].name}\'s Storm Harvest gathers $got.',
      );
    }
  }

  // ---- The island ---------------------------------------------------------------------------

  /// The 30 sea sides of the coast, in order around the island.
  List<Edge> get coastSides {
    final sides = [
      for (final t in tiles.keys)
        for (final e in t.sides)
          if (!tiles.containsKey(e.a) || !tiles.containsKey(e.b)) e,
    ];
    double angle(Edge e) {
      final x = math.sqrt(3) * (e.a.q + e.b.q + (e.a.r + e.b.r) / 2), y = 1.5 * (e.a.r + e.b.r);
      return math.atan2(y, x);
    }

    return sides..sort((x, y) => angle(x).compareTo(angle(y)));
  }

  /// 9 harbours spread evenly round the coast, their kinds shuffled.
  void _makeHarbours() {
    final kinds = <Resource?>[for (var i = 0; i < Rules.generalHarbours; i++) null, ...Resource.values];
    _rng.shuffle(kinds);
    final sides = coastSides;
    var at = 0;
    for (var i = 0; i < kinds.length; i++) {
      harbours.add(Harbour(sides[at % sides.length], kinds[i]));
      at += Rules.harbourGaps[i % Rules.harbourGaps.length];
    }
  }

  void _makeIsland() {
    final land = Hex.disc(Rules.islandRadius);
    // Every terrain, fishing grounds included, can be anywhere.
    final bag = [
      for (final e in Rules.terrainCounts.entries)
        for (var i = 0; i < e.value; i++) e.key,
    ];
    _rng.shuffle(bag);
    final terrainOf = <Hex, Terrain>{for (var i = 0; i < land.length; i++) land[i]: bag[i]};
    // Numbers: the busiest ones (6 and 8) are never next to each other.
    final producing = [
      for (final h in land)
        if (terrainOf[h] != Terrain.desert) h,
    ];
    final nums = [...Rules.numbers];
    final numberOf = <Hex, int>{};
    for (var tries = 0; ; tries++) {
      _rng.shuffle(nums);
      numberOf
        ..clear()
        ..addAll({for (var i = 0; i < producing.length; i++) producing[i]: nums[i]});
      bool hot(Hex h) => numberOf[h] == 6 || numberOf[h] == 8;
      final ok = producing.every((h) => !hot(h) || h.neighbors.every((n) => !hot(n)));
      if (ok || tries > 500) break;
    }
    for (final h in land) {
      tiles[h] = Tile(h, terrainOf[h]!, numberOf[h]);
    }
  }
}
