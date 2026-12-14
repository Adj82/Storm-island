/// Every rule number of Stormbound Isles in one place, so balancing means editing this file.
library;

import 'geometry.dart';

enum Resource {
  wheat('Wheat'),
  wood('Wood'),
  stone('Stone'),
  fish('Fish'),
  clay('Clay');

  const Resource(this.label);
  final String label;
}

/// What a land tile is, and what it produces.
enum Terrain {
  fields('Fields', Resource.wheat),
  forest('Forest', Resource.wood),
  quarry('Quarry', Resource.stone),
  fishery('Fishing grounds', Resource.fish),
  clayPit('Clay pit', Resource.clay),
  desert('Desert', null);

  const Terrain(this.label, this.resource);
  final String label;
  final Resource? resource;
}

/// What a disaster does to a tile's production over the 5 rounds after it strikes.
/// Each box multiplies the tile's output in one round: 0 = nothing, 1 = normal, 2 = double.
enum Pattern {
  rich('Rich', [2, 2, 1, 1, 1]),
  reborn('Reborn', [0, 0, 2, 2, 1]),
  shaken('Shaken', [0, 0, 1, 1, 1]);

  const Pattern(this.label, this.boxes);
  final String label;
  final List<int> boxes;
}

enum EventKind {
  flood('Flood'),
  volcano('Volcano'),
  apocalypse('Apocalypse');

  const EventKind(this.label);
  final String label;
}

enum BuildKind { tunnel, bunker, stronghold }

/// The island's lore cards, bought from one shuffled deck like Catan's development cards.
/// Fewer Totem Calls than Catan has Knights; Storm Wards take their place.
enum DevCard {
  ward(
    'Storm Ward',
    7,
    'Guard one of your buildings, Strongholds included: the next Apocalypse leaves it untouched. Play it before the Apocalypse strikes.',
  ),
  totem('Totem Call', 6, 'Move the totem, as on a 7, and take 1 resource from a rival there.'),
  relic('Ancient Relic', 4, 'Worth 1 point. Kept hidden until the end.'),
  sappers('Sappers', 2, 'Dig 2 Tunnels for free.'),
  bounty('Bounty', 3, 'Take any 2 resources from the bank.'),
  tribute('Tribute', 2, 'Name a resource: every rival hands you all of theirs.');

  const DevCard(this.label, this.count, this.text);
  final String label;

  /// How many are in the deck.
  final int count;
  final String text;
}

/// The two titles worth points that move between players, like Longest Road and Largest Army.
enum Award {
  tunnel('Great Tunnel', 'Longest unbroken line of Tunnels, at least 5'),
  warden('Island Warden', 'Most Totem Calls and Storm Wards played, at least 3');

  const Award(this.label, this.text);
  final String label;
  final String text;
}

/// A hand of resources.
class Bag {
  Bag([Map<Resource, int>? counts]) {
    if (counts != null) _n.addAll(counts);
  }
  factory Bag.fromJson(Map<String, dynamic> j) =>
      Bag({for (final e in j.entries) Resource.values.byName(e.key): (e.value as num).toInt()});

  final Map<Resource, int> _n = {};

  int operator [](Resource r) => _n[r] ?? 0;
  void operator []=(Resource r, int v) => v == 0 ? _n.remove(r) : _n[r] = v;

  int get total => _n.values.fold(0, (a, b) => a + b);
  bool get isEmpty => total == 0;

  /// No negative counts. A bag that arrives from outside (a saved match, another device)
  /// must pass this before it is traded or discarded, or a negative count would add cards.
  bool get isValid => _n.values.every((v) => v >= 0);
  bool covers(Bag cost) => Resource.values.every((r) => this[r] >= cost[r]);
  void add(Bag o) {
    for (final r in Resource.values) {
      this[r] = this[r] + o[r];
    }
  }

  void subtract(Bag o) {
    for (final r in Resource.values) {
      this[r] = this[r] - o[r];
    }
  }

  Bag copy() => Bag(Map.of(_n));

  /// What is still missing to pay [cost].
  Bag shortfall(Bag cost) => Bag({
    for (final r in Resource.values)
      if (cost[r] > this[r]) r: cost[r] - this[r],
  });

  Map<String, int> toJson() => {
    for (final r in Resource.values)
      if (this[r] != 0) r.name: this[r],
  };

  @override
  String toString() => isEmpty
      ? 'nothing'
      : [
          for (final r in Resource.values)
            if (this[r] != 0) '${this[r]} ${r.label}',
        ].join(', ');
}

abstract final class Rules {
  static const minPlayers = 3;

  /// 19 tiles hold up to 4 players; a larger map for 5–6 comes later as an extension.
  static const maxPlayers = 4;

  static const targetPoints = 10;
  static const bunkerPoints = 1;
  static const strongholdPoints = 2;

  static const maxTunnels = 15;
  static const maxBunkers = 5;
  static const maxStrongholds = 4;

  /// How often a thrown 7 is thrown again (once): a 7 comes about 1 roll in 7.5 instead of 1
  /// in 6, a little rarer than fair dice.
  static const sevenRethrowPercent = 25;

  /// On a 7, everyone holding more resource cards than this discards half of them (rounded down).
  static const handLimit = 7;

  /// Trading with the bank: this many of one resource for 1 of any other.
  static const bankRate = 4;

  /// How many times an offer between two players can be sent back changed, in all, before it
  /// must be accepted or declined.
  static const maxCounters = 3;

  /// How many trade offers a player may put to the table in one turn. Keeps a turn moving
  /// (online, every answer would otherwise restart the turn timer).
  static const offersPerTurn = 3;

  /// Harbours on the coast give a better rate to whoever has a building on one of their
  /// 2 corners: a general harbour takes 3 of anything, a special one 2 of its own resource.
  static const harbourRate = 3;
  static const specialHarbourRate = 2;

  /// 9 harbours: 4 general ones and one special harbour per resource.
  static const generalHarbours = 4;

  /// Spacing between harbours, counted in sea sides along the 30-side coast.
  static const harbourGaps = [3, 3, 4, 3, 3, 4, 3, 3, 4];

  /// Costs follow Catan's: wood is lumber, clay brick, wheat grain, fish wool, stone ore.
  /// Tunnel = road, Bunker = settlement, Stronghold = city, lore card = development card.
  static Bag cost(BuildKind k) => switch (k) {
    BuildKind.tunnel => Bag({Resource.wood: 1, Resource.clay: 1}),
    BuildKind.bunker => Bag({Resource.wood: 1, Resource.clay: 1, Resource.wheat: 1, Resource.fish: 1}),
    BuildKind.stronghold => Bag({Resource.stone: 3, Resource.wheat: 2}),
  };

  static final cardCost = Bag({Resource.stone: 1, Resource.fish: 1, Resource.wheat: 1});

  /// A Feast: once a turn, one of your Bunkers sends an Expedition, as a Stronghold does.
  static final feastCost = Bag({Resource.wheat: 1, Resource.fish: 1});

  /// Food stores: once an Apocalypse is announced, shelter one building so it stands through it.
  static final storesCost = Bag({Resource.wheat: 2, Resource.fish: 2});

  /// The Great Tunnel and the Island Warden are each worth this many points.
  static const awardPoints = 2;
  static const greatTunnelMin = 5;
  static const wardenMin = 3;

  /// What a Bounty card takes from the bank.
  static const bountyTake = 2;

  /// The free Tunnels a Sappers card digs.
  static const sappersTunnels = 2;

  // ---- The island ---------------------------------------------------------------------------

  /// 19 land tiles: the centre, a middle ring of 6 and a coast of 12.
  static const islandRadius = 2;

  static const terrainCounts = {
    Terrain.forest: 4,
    Terrain.fields: 4,
    Terrain.fishery: 4,
    Terrain.clayPit: 3,
    Terrain.quarry: 3,
    Terrain.desert: 1,
  };

  /// One number per tile except the desert. A 7 is never on a tile.
  static const numbers = [2, 3, 3, 4, 4, 5, 5, 6, 6, 8, 8, 9, 9, 10, 10, 11, 11, 12];

  /// How many of the 36 dice combinations roll [n]: how often a tile with that number produces.
  static int pips(int n) => n == 7 ? 0 : 6 - (n - 7).abs();

  // ---- Events -------------------------------------------------------------------------------

  /// A disaster strikes at the start of every 5th round (5, 10, 15...),
  /// announced at the start of the round before.
  static const eventEvery = 5;

  static bool isWarningRound(int round) => round % eventEvery == eventEvery - 1;
  static bool isEventRound(int round) => round % eventEvery == 0;

  /// How much likelier the Apocalypse gets with each disaster that is not one, in percent.
  static const apocalypseStep = 40;
  static const apocalypseCap = 80;

  /// Right after an Apocalypse, the chance that the next event is another one.
  static const apocalypseAgain = 5;

  /// Chance in percent that the next event is the Apocalypse. Never the first event;
  /// +40% for each disaster since the last one (at most 80%); only 5% right after one.
  static int apocalypseChance({required int eventsSinceApocalypse, required bool hadApocalypse}) {
    if (eventsSinceApocalypse == 0) return hadApocalypse ? apocalypseAgain : 0;
    return (apocalypseStep * eventsSinceApocalypse).clamp(0, apocalypseCap);
  }

  /// The totem. Whoever rolls a 7 moves it to any land tile and takes this many resources
  /// from a rival with a building on that tile. It never stops a tile producing. A Flood or
  /// Volcano strikes its usual tiles as always, plus the tile the totem stands on when it hits.
  static const totemSteal = 1;

  /// Where a Volcano erupts: centre tiles are likelier. Weight by ring (centre, middle, coast).
  static const volcanoWeightByRing = [6, 3, 1];

  /// What each disaster does to each resource. Every resource has one disaster that
  /// helps it and one that hurts it.
  static const effects = {
    EventKind.flood: {
      Resource.wheat: Pattern.shaken,
      Resource.wood: Pattern.rich,
      Resource.stone: Pattern.shaken,
      Resource.fish: Pattern.rich,
      Resource.clay: Pattern.reborn,
    },
    EventKind.volcano: {
      Resource.wheat: Pattern.reborn,
      Resource.wood: Pattern.shaken,
      Resource.stone: Pattern.rich,
      Resource.fish: Pattern.shaken,
      Resource.clay: Pattern.shaken,
    },
  };

  /// The tiles a Flood hits: the whole coast.
  static List<Hex> floodTiles() => [
    for (final h in Hex.disc(islandRadius))
      if (h.ring == islandRadius) h,
  ];

  /// The tiles a Volcano erupting on [crater] hits: the crater and every land tile around it.
  static List<Hex> volcanoTiles(Hex crater) => [
    crater,
    for (final n in crater.neighbors)
      if (n.ring <= islandRadius) n,
  ];
}
