// Plays bot-only games of the new rules and prints how they went.
//
//   dart run bin/isles_sim.dart                    1000 games each for 3 and 4 players
//   dart run bin/isles_sim.dart --games 200 --players 4
//   dart run bin/isles_sim.dart --games 500 --players 3 --from 501   games 501–1000
import 'package:stormbound_client/isles/isles.dart';

void main(List<String> args) {
  String? opt(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final games = int.tryParse(opt('games') ?? '') ?? 1000;
  _first = int.tryParse(opt('from') ?? '') ?? 1;
  _levels = [for (final l in (opt('levels') ?? '').split(',')) if (l.isNotEmpty) BotLevel.values.byName(l)];
  final counts = switch (opt('players')) {
    null || 'all' => [3, 4],
    final p => [int.parse(p)],
  };
  for (final n in counts) {
    _run(n, games);
  }
}

/// The first game's number, so several runs can split a big sample (`--from 1001`).
var _first = 1;

/// Bot levels by seat (`--levels hard,normal,normal`); missing seats play Normal.
var _levels = <BotLevel>[];

void _run(int players, int games) {
  final rounds = <int>[];
  final wins = List.filled(players, 0);
  final events = {for (final k in EventKind.values) k: 0};
  final apocalypsesPerGame = <int>[];
  final craterRing = [0, 0, 0];
  var totemMoves = 0, steals = 0, totemExtra = 0, disasters = 0;
  var stalled = 0, homeOnly = 0, lostToApocalypse = 0, apocalypseStrikes = 0;
  var expeditions = 0, expeditionGain = 0, bankTrades = 0, harbourTrades = 0, offers = 0, accepted = 0;
  final built = {for (final k in BuildKind.values) k: 0};
  final playedCards = {for (final c in DevCard.values) c: 0};
  var feasts = 0, stores = 0;
  var cardsBought = 0, winnerAwardPoints = 0, winnerRelics = 0;
  final awardHeld = {for (final a in Award.values) a: 0};

  for (var seed = _first; seed < _first + games; seed++) {
    final g = Game(GameConfig(seed: 7919 * seed, names: [for (var i = 0; i < players; i++) 'P$i']));
    final bots = [for (var i = 0; i < players; i++) Bot(i, level: i < _levels.length ? _levels[i] : BotLevel.normal)];
    var apocalypses = 0;
    Announcement? seen;
    while (!g.isOver && g.round < 150) {
      final pointsBefore = [for (var i = 0; i < players; i++) g.points(i)];
      final a = bots[g.actor].decide(g);
      if (a case Expedition(:final tile)) expeditionGain += g.expeditionYield(tile);
      if (a case PlaceTotem(:final from)) {
        totemMoves++;
        if (from != null) steals++;
      }
      if (a case BankTrade(:final player, :final give) when g.tradeRate(player, give) < Rules.bankRate) harbourTrades++;
      g.apply(a);
      switch (a) {
        case Expedition():
          expeditions++;
        case Feast():
          feasts++;
        case StoreFood():
          stores++;
        case BankTrade():
          bankTrades++;
        case OfferTrade():
          offers++;
        case AnswerOffer(:final accept) when accept:
          accepted++;
        case BuildTunnel():
          built[BuildKind.tunnel] = built[BuildKind.tunnel]! + 1;
        case BuildBunker():
          built[BuildKind.bunker] = built[BuildKind.bunker]! + 1;
        case BuildStronghold():
          built[BuildKind.stronghold] = built[BuildKind.stronghold]! + 1;
        case BuyCard():
          cardsBought++;
        case PlayCard(:final card):
          playedCards[card] = playedCards[card]! + 1;
        default:
      }
      final e = g.lastEvent;
      if (e != null && !identical(e, seen)) {
        seen = e;
        events[e.kind] = events[e.kind]! + 1;
        if (e.crater != null) craterRing[e.crater!.ring]++;
        if (e.kind != EventKind.apocalypse) {
          disasters++;
          if (g.lastTotem case final t? when !e.tiles.contains(t)) totemExtra++;
        }
        if (e.kind == EventKind.apocalypse) {
          apocalypses++;
          apocalypseStrikes++;
          for (var i = 0; i < players; i++) {
            lostToApocalypse += pointsBefore[i] - g.points(i);
            if (g.points(i) == 1) homeOnly++;
          }
        }
      }
    }
    if (!g.isOver) {
      stalled++;
      continue;
    }
    rounds.add(g.round);
    wins[g.winner!]++;
    for (final MapEntry(key: a, value: h) in g.awards.entries) {
      awardHeld[a] = awardHeld[a]! + 1;
      if (h == g.winner) winnerAwardPoints += Rules.awardPoints;
    }
    winnerRelics += g.players[g.winner!].has(DevCard.relic);
    apocalypsesPerGame.add(apocalypses);
  }

  rounds.sort();
  String pct(num x, num of) => of == 0 ? '-' : '${(100 * x / of).toStringAsFixed(1)}%';
  final done = rounds.length;
  final totalEvents = events.values.fold(0, (a, b) => a + b);
  final atLeastOne = apocalypsesPerGame.where((n) => n > 0).length;
  print('==== $players players, $games games (bots) ====');
  print('Finished: $done   stalled past round 150: $stalled');
  if (done > 0) {
    print(
      'Rounds to win: median ${rounds[done ~/ 2]}, middle half ${rounds[done ~/ 4]}–${rounds[done * 3 ~/ 4]}, '
      'shortest ${rounds.first}, longest ${rounds.last}',
    );
  }
  print('Wins by seat: ${[for (var i = 0; i < players; i++) pct(wins[i], done)].join('  ')}');
  print(
    'Events per game: ${(totalEvents / games).toStringAsFixed(2)}  '
    '(Flood ${pct(events[EventKind.flood]!, totalEvents)}, Volcano ${pct(events[EventKind.volcano]!, totalEvents)}, '
    'Apocalypse ${pct(events[EventKind.apocalypse]!, totalEvents)})',
  );
  print('Games with at least one Apocalypse: ${pct(atLeastOne, done)}');
  if (apocalypseStrikes > 0) {
    print(
      'Points lost per Apocalypse (all players): ${(lostToApocalypse / apocalypseStrikes).toStringAsFixed(1)}; '
      'players left with only their Home: ${(homeOnly / apocalypseStrikes).toStringAsFixed(2)} per Apocalypse',
    );
  }
  final craters = craterRing.fold(0, (a, b) => a + b);
  print(
    'Volcano craters: centre ${pct(craterRing[0], craters)}, middle ring ${pct(craterRing[1], craters)}, '
    'coast ${pct(craterRing[2], craters)}',
  );
  print(
    'Totem: ${(totemMoves / games).toStringAsFixed(1)} moves per game (${pct(steals, totemMoves)} with a steal); '
    'Floods and Volcanoes with an extra tile from the totem: ${pct(totemExtra, disasters)}',
  );
  print(
    'Per game: ${(built[BuildKind.tunnel]! / games).toStringAsFixed(1)} Tunnels, '
    '${(built[BuildKind.bunker]! / games).toStringAsFixed(1)} Bunkers, '
    '${(built[BuildKind.stronghold]! / games).toStringAsFixed(1)} Strongholds, '
    '${(expeditions / games).toStringAsFixed(1)} Expeditions '
    '(${expeditions == 0 ? 0 : (expeditionGain / expeditions).toStringAsFixed(2)} resources each), '
    '${(bankTrades / games).toStringAsFixed(1)} bank trades (${pct(harbourTrades, bankTrades)} at a harbour), '
    '${(offers / games).toStringAsFixed(1)} offers (${pct(accepted, offers)} accepted)',
  );
  print(
    'Wheat and Fish: ${(feasts / games).toStringAsFixed(1)} Feasts and '
    '${(stores / games).toStringAsFixed(1)} food stores per game',
  );
  print(
    'Lore cards: ${(cardsBought / games).toStringAsFixed(1)} bought per game; played per game: '
    '${[for (final c in DevCard.values)
      if (c != DevCard.relic) '${c.label} ${(playedCards[c]! / games).toStringAsFixed(1)}'].join(', ')}',
  );
  print(
    'Awards held at the end: ${[for (final a in Award.values) '${a.label} ${pct(awardHeld[a]!, done)}'].join(', ')}; '
    'winners score ${(winnerAwardPoints / done).toStringAsFixed(2)} points from awards and '
    '${(winnerRelics / done).toStringAsFixed(2)} from Relics on average',
  );
  print('');
}
