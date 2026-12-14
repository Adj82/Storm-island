/// The tutorial: a real match against two Easy bots, with a guide that stops the play to
/// explain each part of the game the first time it matters.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/prefs.dart';
import '../isles/isles.dart';
import 'look.dart';
import 'table.dart';
import 'table_screen.dart';

/// One thing the guide explains, shown once, the first time [when] holds.
class Lesson {
  const Lesson(this.id, this.icon, this.title, this.body, this.when, {this.wait = 0, this.tryIt});

  final String id;
  final IconData icon;
  final String title;

  /// Paragraphs of the explanation.
  final List<String> body;

  /// When the lesson becomes due: the game, and the seat of the person learning.
  final bool Function(Game g, int me) when;

  /// Seconds to wait before showing it, so the dice or the cards can land first.
  final double wait;

  /// What to do next, shown under the text in bold ("Tap a glowing corner").
  final String? tryIt;
}

/// Keeps track of which lessons have been shown and which one is on screen.
class Tutor {
  Tutor({List<Lesson>? lessons}) : lessons = lessons ?? Lessons.all;

  final List<Lesson> lessons;
  final Set<String> seen = {};

  /// The lesson on screen; the table waits while there is one.
  Lesson? showing;

  /// A lesson that is due and will show after its wait.
  Lesson? pending;
  Timer? _timer;

  /// The person turned the guide off.
  bool off = false;

  int get shown => seen.length;
  int get total => lessons.length;

  /// The table pauses while a lesson is on screen or about to be.
  bool get holding => !off && (showing != null || pending != null);

  /// Looks for the next lesson due in [g]; calls [changed] when one appears on screen.
  void update(Game g, int me, VoidCallback changed) {
    if (off || showing != null || pending != null) return;
    for (final l in lessons) {
      if (seen.contains(l.id)) continue;
      if (!l.when(g, me)) continue;
      pending = l;
      _timer = Timer(Duration(milliseconds: (l.wait * 1000).round()), () {
        showing = pending;
        pending = null;
        changed();
      });
      return;
    }
  }

  /// The person read the lesson on screen.
  void done() {
    final l = showing;
    if (l != null) seen.add(l.id);
    showing = null;
    if (l?.id == Lessons.endId || l?.id == 'essentials') Prefs.tutorialDone.value = true;
  }

  /// Turns the guide off for the rest of the match.
  void skipAll() {
    off = true;
    showing = null;
    pending = null;
    _timer?.cancel();
    Prefs.tutorialDone.value = true;
  }

  void dispose() => _timer?.cancel();
}

/// Everything the guide explains, in the order it is checked.
abstract final class Lessons {
  static const endId = 'end';

  static bool _myMove(Game g, int me) => g.phase == Phase.play && g.actor == me && g.discarding.isEmpty;
  static bool _mine(Game g, int me, bool Function(Building b) test) =>
      g.buildings.values.any((b) => b.owner == me && test(b));

  static final all = <Lesson>[
    Lesson(
      'welcome',
      Icons.waving_hand_rounded,
      'Welcome to Stormbound Isles',
      [
        'You are a settler on a storm-wrecked island, racing two rivals (Easy bots) to build the strongest '
            'settlement while disasters tear at the land.',
        'The first to reach ${Rules.targetPoints} points wins. This guide stops the game whenever something new '
            'happens and explains it. You can close it with "Skip the guide" at any time.',
      ],
      (g, me) => true,
    ),
    Lesson(
      'tiles',
      Icons.hexagon_outlined,
      'The island and its resources',
      [
        'The island is made of 19 six-sided tiles. Each kind of land produces one resource:',
        'Forest → Wood   ·   Clay pit → Clay   ·   Fields → Wheat\n'
            'Fishing grounds → Fish   ·   Quarry → Stone   ·   Desert → nothing',
        'Resources are the cards you spend to build. The little harbours on the coast give better trades '
            '(more on those later).',
      ],
      (g, me) => true,
    ),
    Lesson(
      'numbers',
      Icons.casino_rounded,
      'Numbers and dots',
      [
        'Every tile except the Desert has a number from 2 to 12. Each turn a player rolls two dice: every tile '
            'showing that number produces for EVERY player with a building on its corners, not only the roller.',
        'The dots under a number show how often it comes up. 6 and 8 (in red) come up most; 2 and 12 hardly ever. '
            'There is no 7 on the island: a 7 is special.',
      ],
      (g, me) => true,
    ),
    Lesson(
      'pieces',
      Icons.castle_rounded,
      'What you build',
      [
        'Tunnels go on the sides of tiles and connect your buildings, like roads. Cost: 1 Wood + 1 Clay.',
        'Bunkers go on corners, where up to 3 tiles meet, and are worth 1 point. Cost: 1 Wood + 1 Clay + 1 Wheat + 1 Fish.',
        'Strongholds upgrade a Bunker: 2 points, and they produce double. Cost: 3 Stone + 2 Wheat.',
      ],
      (g, me) => true,
    ),
    Lesson(
      'setup',
      Icons.flag_rounded,
      'Choosing where to start',
      [
        'Everyone starts with 2 Bunkers, each with a free Tunnel. The order snakes: the last seat places first, '
            'the first seat places last, and then the first seat starts the game. That keeps it fair.',
        'Your rivals choose first. Watch where they go.',
      ],
      (g, me) => g.phase == Phase.setup,
    ),
    Lesson(
      'home',
      Icons.home_rounded,
      'Your Home Bunker',
      [
        'Your first Bunker is your Home, marked H. Nothing, not even the Apocalypse, can destroy it.',
        'A good spot touches 3 tiles with busy numbers (6, 8, 5, 9) and different resources. A Bunker can never '
            'stand right next to another building: there must be at least one empty corner between them.',
      ],
      (g, me) => g.phase == Phase.setup && g.actor == me && g.setupBunker == null && g.setupStep < g.playerCount,
      tryIt: 'Tap a glowing corner to place it.',
    ),
    Lesson(
      'tunnel',
      Icons.linear_scale_rounded,
      'Its free Tunnel',
      [
        'Each starting Bunker comes with one free Tunnel on a side touching it. Point it towards where you want '
            'to grow: new Bunkers must touch your Tunnels.',
      ],
      (g, me) => g.phase == Phase.setup && g.actor == me && g.setupBunker != null,
      tryIt: 'Tap a glowing side next to your Bunker.',
    ),
    Lesson(
      'second',
      Icons.add_home_rounded,
      'Your second Bunker',
      [
        'Your second Bunker gives you 1 card of each resource around it straight away, so you start with up to '
            '3 cards. Try to cover resources your Home lacks.',
      ],
      (g, me) => g.phase == Phase.setup && g.actor == me && g.setupBunker == null && g.setupStep >= g.playerCount,
      tryIt: 'Tap a glowing corner.',
    ),
    Lesson(
      'table',
      Icons.groups_rounded,
      'Reading the table',
      [
        'Each player has a card in a corner of the screen: their points, how many cards they hold, their lore '
            'cards, and their buildings. The glowing card is the player whose turn it is.',
        'Your own resource cards are at the bottom left. The line in the middle tells you what to do next or what '
            'just happened; the scroll button at the top shows the full story of the match.',
      ],
      (g, me) => g.phase == Phase.play,
      wait: 1.2,
    ),
    Lesson(
      'roll',
      Icons.casino_rounded,
      'Your turn: roll the dice',
      [
        'Every turn starts with a roll. Watch the cards fly from the tiles to whoever gets them: a Bunker '
            'collects 1, a Stronghold 2.',
      ],
      (g, me) => _myMove(g, me) && !g.rolled && !g.placingTotem,
      tryIt: 'Tap "Roll the dice".',
    ),
    Lesson(
      'moves',
      Icons.construction_rounded,
      'What you can do after rolling',
      [
        'The buttons at the bottom right are your moves. Each one shows its cost, and is dim when you cannot use '
            'it: hold the pointer over it to see why.',
        'Tunnel, Bunker and Stronghold: tap one, then tap a glowing spot on the island. Lore card: buy a card '
            'with a special power. Trade: swap cards with the bank or your rivals. End turn: pass the dice on.',
        'You can do as many moves as you can pay for, in any order.',
      ],
      (g, me) => _myMove(g, me) && g.rolled && !g.placingTotem,
      wait: 2.6,
    ),
    Lesson(
      'seven',
      Icons.whatshot_rounded,
      'A 7: the totem',
      [
        'A 7 makes nothing. Instead, anyone holding more than ${Rules.handLimit} resource cards must throw away half '
            'of them, so don\'t hoard.',
        'Then the roller moves the totem to any tile and takes 1 random card from a rival with a building there. '
            'The totem also draws the next Flood or Volcano: its tile is hit as well.',
      ],
      (g, me) => g.placingTotem || g.discarding.isNotEmpty,
      wait: 1.8,
    ),
    Lesson(
      'trade',
      Icons.swap_horiz_rounded,
      'Trading',
      [
        'Short of something? Tap Trade. The bank swaps 4 of one resource for 1 of another.',
        'Harbours are better: with a building on a harbour\'s corner you trade 3 for 1 (general harbour) or 2 for '
            '1 (a harbour for one resource). Your best rate is used by itself.',
        'You can also offer a swap to your rivals: they accept, decline, or send a counter-offer.',
      ],
      (g, me) => _myMove(g, me) && g.rolled && !g.placingTotem && g.round >= 2,
      wait: 1.0,
    ),
    Lesson(
      'lore',
      Icons.auto_stories_rounded,
      'Lore cards',
      [
        'A lore card costs 1 Stone + 1 Fish + 1 Wheat and is drawn from a deck of 24:',
        'Storm Ward: guard a building from the next Apocalypse.  Totem Call: move the totem and rob, like a 7.  '
            'Ancient Relic: a hidden point.  Sappers: 2 free Tunnels.  Bounty: take any 2 resources.  '
            'Tribute: every rival hands you all of one resource.',
        'Play at most one a turn, and not on the turn you bought it.',
      ],
      (g, me) => _myMove(g, me) && g.rolled && (g.round >= 3 || g.players[me].cards.isNotEmpty),
      wait: 1.0,
    ),
    Lesson(
      'feast',
      Icons.restaurant_rounded,
      'Feast',
      [
        'Wheat and Fish feed your people. Once a turn, a Feast (1 Wheat + 1 Fish) lets one of your Bunkers send an '
            'Expedition: pick a tile next to it and bring back what it makes this round, whatever the dice said.',
        'Use it to get exactly the card you are missing.',
      ],
      (g, me) =>
          _myMove(g, me) &&
          g.rolled &&
          !g.placingTotem &&
          g.players[me].hand.covers(Rules.feastCost) &&
          _mine(g, me, (b) => !b.stronghold),
      wait: 1.0,
    ),
    Lesson(
      'warning',
      Icons.warning_amber_rounded,
      'A disaster is coming',
      [
        'Every ${Rules.eventEvery} rounds a disaster strikes, and it is always announced one round before. The tiles it will '
            'hit are outlined on the island, and the bar at the top says what is coming.',
        'A Flood covers the whole coast. A Volcano erupts on one tile (usually near the middle) and hits the tiles '
            'around it. The totem\'s tile is hit too.',
      ],
      (g, me) => g.next != null && g.next!.kind != EventKind.apocalypse,
      wait: 3.0,
    ),
    Lesson(
      'patterns',
      Icons.grid_view_rounded,
      'Rich, Reborn and Shaken',
      [
        'A disaster changes what the hit tiles make for the next 5 rounds. The strip of 5 boxes under a tile shows it:',
        'Rich ×2 ×2 ×1 ×1 ×1 (double at first)  ·  Reborn ×0 ×0 ×2 ×2 ×1 (nothing, then double)  ·  '
            'Shaken ×0 ×0 ×1 ×1 ×1 (nothing for 2 rounds).',
        'Each resource has one disaster that helps it and one that hurts it: Floods are good for Wood and Fish, '
            'Volcanoes for Stone. Tap or hover a tile to see what is happening to it.',
      ],
      (g, me) => g.lastEvent != null && g.lastEvent!.kind != EventKind.apocalypse,
      wait: 3.0,
    ),
    Lesson(
      'apocalypse',
      Icons.thunderstorm_rounded,
      'The Apocalypse',
      [
        'Some disasters are the Apocalypse instead. Its chance grows with every disaster (the top bar shows it). '
            'It hits buildings, not tiles: every Stronghold drops to a Bunker, and every other Bunker is destroyed. '
            'Homes and Tunnels always stay.',
        'Points come from what you have now, so an Apocalypse can turn the game around.',
      ],
      (g, me) => g.phase == Phase.play && g.lastEvent != null,
      wait: 6.0,
    ),
    Lesson(
      'shelter',
      Icons.shield_rounded,
      'The Apocalypse is coming!',
      [
        'You have one round to protect what you built:',
        'Storm Ward (lore card): guards one building.  Food stores (2 Wheat + 2 Fish): shelter one building, '
            'only now that the Apocalypse is announced.  Strongholds only crack back into Bunkers.',
        'Don\'t build new Bunkers now: they would be gone next round.',
      ],
      (g, me) => g.next?.kind == EventKind.apocalypse,
      wait: 3.0,
    ),
    Lesson(
      'expedition',
      Icons.explore_rounded,
      'Expeditions',
      [
        'Each Stronghold can send one free Expedition every turn: tap Expedition, then a tile next to the '
            'Stronghold. It brings back what that tile makes this round (+1, +2 when Rich, +0 when stopped).',
      ],
      (g, me) => _myMove(g, me) && g.rolled && _mine(g, me, (b) => b.stronghold),
      wait: 1.0,
    ),
    Lesson(
      'awards',
      Icons.emoji_events_rounded,
      'Awards',
      [
        'Two awards are worth 2 points each and can change hands:',
        'Great Tunnel: the longest unbroken line of Tunnels (at least ${Rules.greatTunnelMin}).  Island Warden: the most '
            'Totem Calls and Storm Wards played (at least ${Rules.wardenMin}).',
      ],
      (g, me) => g.phase == Phase.play && [for (var p = 0; p < g.playerCount; p++) g.longestTunnel(p)].any((n) => n >= 4),
      wait: 1.5,
    ),
    Lesson(
      'final',
      Icons.flag_circle_rounded,
      'The final round',
      [
        'Someone has ${Rules.targetPoints} points! The round is played to its end, so everyone gets the same number of '
            'turns. Then the highest score wins (on a tie, whoever got there first).',
      ],
      (g, me) => g.finalRound,
      wait: 1.0,
    ),
    Lesson(
      'essentials',
      Icons.school_rounded,
      'You know the essentials',
      [
        'That is the whole game. Play on to win this match (the guide still pops up for anything you have not '
            'seen yet), or leave with the back arrow at the top left whenever you like.',
      ],
      (g, me) => g.phase == Phase.play && g.round >= 10 && g.actor == me && !g.rolled,
      wait: 0.5,
    ),
    Lesson(
      endId,
      Icons.celebration_rounded,
      'You know the whole game',
      [
        'That is everything. Try Play vs bots next and pick Normal or Hard, or play friends online.',
        'The rules are always one tap away: the book button at the top.',
      ],
      (g, me) => g.isOver,
      wait: 2.0,
    ),
  ];
}

/// A tutorial match: you and two Easy bots on a fixed island, with the guide on.
class TutorialScreen extends StatelessWidget {
  const TutorialScreen({super.key, required this.name});
  final String name;

  /// The island the tutorial is played on.
  static const seed = 20261214;

  @override
  Widget build(BuildContext context) => TableScreen(
    config: GameConfig(seed: seed, names: [name, 'Bot Gale', 'Bot Ember']),
    seats: const [Seat.human, Seat.bot, Seat.bot],
    levels: const [BotLevel.easy, BotLevel.easy, BotLevel.easy],
    save: false,
    tutor: Tutor(),
  );
}

/// The guide's card: what is happening, why it matters, and what to do next.
class CoachCard extends StatelessWidget {
  const CoachCard({super.key, required this.tutor, required this.onDone, required this.onSkip});
  final Tutor tutor;
  final VoidCallback onDone;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final l = tutor.showing!;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        key: ValueKey('lesson-${l.id}'),
        constraints: const BoxConstraints(maxWidth: 560),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xF22A2119), Color(0xF2171310)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Look.bronze.withValues(alpha: 0.75), width: 1.3),
          boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, 10))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0xFFF0CB82), Color(0xFFC8963E), Color(0xFF7A5524)]),
                  ),
                  child: Icon(l.icon, color: const Color(0xFF1A130A), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l.title,
                    style: const TextStyle(
                      fontFamily: 'Cinzel',
                      fontWeight: FontWeight.w700,
                      fontSize: 20,
                      color: Look.parchment,
                    ),
                  ),
                ),
                Text(
                  'Guide ${tutor.shown + 1}/${tutor.total}',
                  style: TextStyle(color: Look.parchment.withValues(alpha: 0.45), fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final p in l.body)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  p,
                  style: TextStyle(fontSize: 15, height: 1.45, color: Look.parchment.withValues(alpha: 0.85)),
                ),
              ),
            if (l.tryIt != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 6),
                child: Row(
                  children: [
                    const Icon(Icons.touch_app_rounded, color: Look.ember, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l.tryIt!,
                        style: const TextStyle(color: Look.ember, fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (l.id != Lessons.endId)
                  TextButton(
                    key: const Key('skipGuide'),
                    onPressed: onSkip,
                    child: Text('Skip the guide', style: TextStyle(color: Look.parchment.withValues(alpha: 0.5))),
                  ),
                const Spacer(),
                FilledButton(
                  key: const Key('gotIt'),
                  style: FilledButton.styleFrom(backgroundColor: Look.bronze, foregroundColor: const Color(0xFF1A130A)),
                  onPressed: onDone,
                  child: Text(l.tryIt != null ? 'Got it, let me try' : 'Got it'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
