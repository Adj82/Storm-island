/// Everything a player can do. The engine checks each one with `validate` before `apply`.
library;

import 'geometry.dart';
import 'rules.dart';

/// The names saved matches and online rooms used before the Dec 16, 2026 renaming (Bunker -> Inn,
/// Tunnel -> Passage, Stronghold -> Guildhall, Sappers -> Masons), so they still load.
const _oldNames = {
  'placeBunker': 'placeInn',
  'placeTunnel': 'placePassage',
  'buildTunnel': 'buildPassage',
  'buildBunker': 'buildInn',
  'buildStronghold': 'buildGuildhall',
  'sappers': 'masons',
};

String _current(String name) => _oldNames[name] ?? name;

sealed class Action {
  const Action(this.player);
  final int player;

  String get type;
  Map<String, Object?> toJson();

  static Action fromJson(Map<String, dynamic> j) {
    final p = (j['player'] as num).toInt();
    Vertex v() => Vertex.fromJson(j['at'] as List<dynamic>);
    Edge e() => Edge.fromJson(j['at'] as List<dynamic>);
    Bag bag(String k) => Bag.fromJson((j[k] as Map).cast<String, dynamic>());
    return switch (_current(j['type'] as String)) {
      'placeInn' => PlaceInn(p, v()),
      'placePassage' => PlacePassage(p, e()),
      'roll' => Roll(p),
      'placeTotem' => PlaceTotem(p, Hex.fromJson(j['tile'] as List<dynamic>), from: (j['from'] as num?)?.toInt()),
      'expedition' => Expedition(p, v(), Hex.fromJson(j['tile'] as List<dynamic>)),
      'feast' => Feast(p, v(), Hex.fromJson(j['tile'] as List<dynamic>)),
      'storeFood' => StoreFood(p, v()),
      'buildPassage' => BuildPassage(p, e()),
      'buildInn' => BuildInn(p, v()),
      'buildGuildhall' => BuildGuildhall(p, v()),
      'bankTrade' => BankTrade(
        p,
        Resource.values.byName(j['give'] as String),
        Resource.values.byName(j['get'] as String),
      ),
      'offerTrade' => OfferTrade(
        p,
        (j['to'] as num).toInt(),
        bag('give'),
        bag('get'),
        also: [for (final x in j['also'] as List<dynamic>? ?? const []) (x as num).toInt()],
      ),
      'discard' => Discard(p, bag('cards')),
      'answerOffer' => AnswerOffer(p, accept: j['accept'] as bool),
      'counterOffer' => CounterOffer(p, bag('give'), bag('get')),
      'cancelOffer' => CancelOffer(p),
      'buyCard' => BuyCard(p),
      'playCard' => PlayCard(
        p,
        DevCard.values.byName(_current(j['card'] as String)),
        at: j['at'] == null ? null : v(),
        picks: [for (final r in (j['picks'] as List<dynamic>? ?? const [])) Resource.values.byName(r as String)],
      ),
      'endTurn' => EndTurn(p),
      final t => throw FormatException('Unknown action $t'),
    };
  }
}

// ---- Setup: each player places 2 Inns, each with a Passage, in snake order ---------------

/// A starting Inn. The first one a player places is their Home Inn, which no Reckoning destroys.
class PlaceInn extends Action {
  const PlaceInn(super.player, this.at);
  final Vertex at;
  @override
  String get type => 'placeInn';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson()};
}

/// The free Passage that goes with a starting Inn, touching it.
class PlacePassage extends Action {
  const PlacePassage(super.player, this.at);
  final Edge at;
  @override
  String get type => 'placePassage';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson()};
}

// ---- A turn: roll, then expeditions, trades and builds in any order, then end -------------

class Roll extends Action {
  const Roll(super.player);
  @override
  String get type => 'roll';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player};
}

/// After rolling a 7: move the totem to any land tile and take 1 random resource from [from],
/// a rival with a building on a corner of that tile. [from] is null when no rival there has
/// anything to take.
class PlaceTotem extends Action {
  const PlaceTotem(super.player, this.tile, {this.from});
  final Hex tile;
  final int? from;
  @override
  String get type => 'placeTotem';
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'player': player,
    'tile': tile.toJson(),
    if (from != null) 'from': from,
  };
}

/// Once per turn per Guildhall: take 1 resource from a tile around it.
class Expedition extends Action {
  const Expedition(super.player, this.at, this.tile);
  final Vertex at;
  final Hex tile;
  @override
  String get type => 'expedition';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson(), 'tile': tile.toJson()};
}

/// Once a turn, for [Rules.feastCost]: one of your Inns sends an Expedition to a tile
/// around it, like a Guildhall's.
class Feast extends Action {
  const Feast(super.player, this.at, this.tile);
  final Vertex at;
  final Hex tile;
  @override
  String get type => 'feast';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson(), 'tile': tile.toJson()};
}

/// Once the Reckoning is announced, for [Rules.storesCost]: shelter one of your buildings so
/// it stands through it, as a Storm Ward does.
class StoreFood extends Action {
  const StoreFood(super.player, this.at);
  final Vertex at;
  @override
  String get type => 'storeFood';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson()};
}

class BuildPassage extends Action {
  const BuildPassage(super.player, this.at);
  final Edge at;
  @override
  String get type => 'buildPassage';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson()};
}

class BuildInn extends Action {
  const BuildInn(super.player, this.at);
  final Vertex at;
  @override
  String get type => 'buildInn';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson()};
}

/// Upgrade one of your Inns.
class BuildGuildhall extends Action {
  const BuildGuildhall(super.player, this.at);
  final Vertex at;
  @override
  String get type => 'buildGuildhall';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'at': at.toJson()};
}

/// [Rules.bankRate] of [give] for 1 [get].
class BankTrade extends Action {
  const BankTrade(super.player, this.give, this.get);
  final Resource give;
  final Resource get;
  @override
  String get type => 'bankTrade';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'give': give.name, 'get': get.name};
}

/// The player whose turn it is offers [give] for [get] to player [to], and to the players in
/// [also] after them: each answers in turn, and the first to accept makes the trade.
class OfferTrade extends Action {
  const OfferTrade(super.player, this.to, this.give, this.get, {this.also = const []});
  final int to;
  final List<int> also;
  final Bag give;
  final Bag get;

  /// Everyone the offer goes to, in the order they answer.
  List<int> get everyone => [to, ...also];

  @override
  String get type => 'offerTrade';
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'player': player,
    'to': to,
    if (also.isNotEmpty) 'also': also,
    'give': give.toJson(),
    'get': get.toJson(),
  };
}

/// After a 7, a player holding more than [Rules.handLimit] cards gives up half of them.
class Discard extends Action {
  const Discard(super.player, this.cards);
  final Bag cards;
  @override
  String get type => 'discard';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'cards': cards.toJson()};
}

/// The player an offer was made to accepts or declines it.
class AnswerOffer extends Action {
  const AnswerOffer(super.player, {required this.accept});
  final bool accept;
  @override
  String get type => 'answerOffer';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'accept': accept};
}

/// The player an offer was made to sends back a changed one instead: they give [give] for
/// [get]. It replaces the offer, and the other player answers it.
class CounterOffer extends Action {
  const CounterOffer(super.player, this.give, this.get);
  final Bag give;
  final Bag get;
  @override
  String get type => 'counterOffer';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player, 'give': give.toJson(), 'get': get.toJson()};
}

class CancelOffer extends Action {
  const CancelOffer(super.player);
  @override
  String get type => 'cancelOffer';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player};
}

/// Buy the top lore card of the deck for [Rules.cardCost].
class BuyCard extends Action {
  const BuyCard(super.player);
  @override
  String get type => 'buyCard';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player};
}

/// Play a lore card from your hand: at most one a turn, and not one bought this turn.
/// A Storm Ward names the building it guards in [at]; a Bounty names its 2 resources in
/// [picks], a Tribute its 1. A Totem Call may be played before rolling.
class PlayCard extends Action {
  const PlayCard(super.player, this.card, {this.at, this.picks = const []});
  final DevCard card;
  final Vertex? at;
  final List<Resource> picks;
  @override
  String get type => 'playCard';
  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'player': player,
    'card': card.name,
    if (at != null) 'at': at!.toJson(),
    if (picks.isNotEmpty) 'picks': [for (final r in picks) r.name],
  };
}

class EndTurn extends Action {
  const EndTurn(super.player);
  @override
  String get type => 'endTurn';
  @override
  Map<String, Object?> toJson() => {'type': type, 'player': player};
}
