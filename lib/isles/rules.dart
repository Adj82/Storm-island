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
  reckoning('The Reckoning');

  const EventKind(this.label);
  final String label;
}

enum BuildKind { passage, inn, guildhall }

/// The five kinds of lore card, each with its own colour on the card's face.
enum LoreFamily {
  storm('Storm', 'Bends or reads the Flood, the Volcano and the Reckoning'),
  spirit('Spirit', 'Moves the totem'),
  earth('Earth', 'Passages and building'),
  sea('Sea', 'Trade, harbours and the bank'),
  relic('Relic', 'Hidden points');

  const LoreFamily(this.label, this.text);
  final String label;
  final String text;
}

/// The island's lore cards, bought from one shuffled deck like Catan's development cards.
/// Fewer Totem Calls than Catan has Knights; Storm Wards take their place. The Storm cards
/// (Dec 18, 2026) are played in the warning round, before a Flood or Volcano strikes.
enum DevCard {
  ward(
    'Storm Ward',
    7,
    LoreFamily.storm,
    'Guard one of your buildings, Guildhalls included: the next Reckoning leaves it untouched. Play it before the Reckoning strikes.',
  ),
  totem('Totem Call', 5, LoreFamily.spirit, 'Move the totem, as on a 7, and take 1 resource from a rival there.'),
  relic('Ancient Relic', 4, LoreFamily.relic, 'Worth 1 point. Kept hidden until the end.'),
  masons('Masons', 2, LoreFamily.earth, 'Build 2 Passages for free.'),
  bounty('Bounty', 2, LoreFamily.sea, 'Take any 2 resources from the bank.'),
  tribute('Tribute', 2, LoreFamily.sea, 'Name a resource: every rival hands you all of theirs.'),
  earthshaker(
    'Earthshaker',
    2,
    LoreFamily.storm,
    'Play while a Volcano is announced: move its crater to a tile next to it. Everything it will hit moves with it.',
  ),
  tideTurner(
    'Tide Turner',
    2,
    LoreFamily.storm,
    'Play while a Flood or Volcano is announced: pick a tile it will hit. That tile turns Rich instead (double for two rounds).',
  ),
  stormHarvest(
    'Storm Harvest',
    2,
    LoreFamily.storm,
    'Play while a Flood or Volcano is announced. When it strikes, take 1 of each hit tile\'s resource for every Inn of yours on it, 2 for every Guildhall (at most 5).',
  ),
  riseFromAsh(
    'Rise from Ash',
    2,
    LoreFamily.storm,
    'Build an Inn for free. After a Reckoning it may also stand where a building fell, with no Passage to it.',
  ),
  secretPassage(
    'Secret Passage',
    2,
    LoreFamily.earth,
    'Build a Passage for free. It may run past a rival\'s building, and your Passages may pass that corner from now on.',
  ),
  hiddenCove(
    'Hidden Cove',
    2,
    LoreFamily.sea,
    'Found a 2:1 harbour for a resource you choose, on a free coast side by one of your buildings.',
  );

  const DevCard(this.label, this.count, this.family, this.text);
  final String label;

  /// How many are in the deck.
  final int count;
  final LoreFamily family;
  final String text;

  /// Played only while a Flood or Volcano is announced (the Earthshaker: only a Volcano).
  bool get warningOnly => this == earthshaker || this == tideTurner || this == stormHarvest;

  /// What the Island Warden counts: the Storm and Spirit cards played.
  bool get forWarden => family == LoreFamily.storm || family == LoreFamily.spirit;
}

/// The two titles worth points that move between players, like Longest Road and Largest Army.
enum Award {
  passage('Great Passage', 'Longest unbroken line of Passages, at least 5'),
  warden('Island Warden', 'Most Storm and Spirit lore cards played, at least 3');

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
  static const innPoints = 1;
  static const guildhallPoints = 2;

  static const maxPassages = 15;
  static const maxInns = 5;
  static const maxGuildhalls = 4;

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
  /// Passage = road, Inn = settlement, Guildhall = city, lore card = development card.
  static Bag cost(BuildKind k) => switch (k) {
    BuildKind.passage => Bag({Resource.wood: 1, Resource.clay: 1}),
    BuildKind.inn => Bag({Resource.wood: 1, Resource.clay: 1, Resource.wheat: 1, Resource.fish: 1}),
    BuildKind.guildhall => Bag({Resource.stone: 3, Resource.wheat: 2}),
  };

  static final cardCost = Bag({Resource.stone: 1, Resource.fish: 1, Resource.wheat: 1});

  /// The Great Passage and the Island Warden are each worth this many points.
  static const awardPoints = 2;
  static const greatPassageMin = 5;
  static const wardenMin = 3;

  /// The most a Storm Harvest brings in.
  static const harvestCap = 5;

  /// The names the Ancient Relics carry, in the order they come out of the deck.
  static const relicNames = ['the Ember Crown', 'the Drowned Bell', 'the Tide Idol', 'the Storm Horn'];

  /// What a Bounty card takes from the bank.
  static const bountyTake = 2;

  /// The free Passages a Masons card builds.
  static const masonsPassages = 2;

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

  /// How much likelier the Reckoning gets with each disaster that is not one, in percent.
  static const reckoningStep = 40;
  static const reckoningCap = 80;

  /// Right after the Reckoning, the chance that the next event is another one.
  static const reckoningAgain = 5;

  /// Chance in percent that the next event is the Reckoning. Never the first event;
  /// +40% for each disaster since the last one (at most 80%); only 5% right after one.
  static int reckoningChance({required int eventsSinceReckoning, required bool hadReckoning}) {
    if (eventsSinceReckoning == 0) return hadReckoning ? reckoningAgain : 0;
    return (reckoningStep * eventsSinceReckoning).clamp(0, reckoningCap);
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
