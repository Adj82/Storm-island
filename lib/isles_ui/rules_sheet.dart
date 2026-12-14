/// The rulebook: a full-screen illustrated book of the rules, in chapters, with the game's own
/// rendered tiles, pieces and cards beside the words. Every number comes from [Rules], so it
/// never goes out of date.
library;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'art.dart';
import 'cards.dart';
import 'look.dart';

void showRulesSheet(BuildContext context) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black87,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => const _Rulebook(),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)),
        child: child,
      ),
    ),
  ),
);

// ---- Type and colour -------------------------------------------------------------------------

const _ink = Color(0xFFE8DCC0);
const _faint = Color(0xFFB3A588);
const _page = Color(0xFF16110C);
const _body = TextStyle(color: _ink, fontSize: 15, height: 1.55);
const _small = TextStyle(color: _faint, fontSize: 13, height: 1.45);
const _chapterTitle = TextStyle(
  fontFamily: 'Cinzel',
  fontSize: 26,
  fontWeight: FontWeight.w700,
  color: Look.parchment,
  height: 1.2,
);
const _sub = TextStyle(fontFamily: 'Cinzel', fontSize: 16, fontWeight: FontWeight.w700, color: Look.bronze);

class _Chapter {
  const _Chapter(this.numeral, this.title, this.icon, this.build);
  final String numeral;
  final String title;
  final IconData icon;
  final Widget Function() build;
}

// ---- The book ----------------------------------------------------------------------------------

class _Rulebook extends StatefulWidget {
  const _Rulebook();

  @override
  State<_Rulebook> createState() => _RulebookState();
}

class _RulebookState extends State<_Rulebook> {
  late final List<_Chapter> chapters = [
    _Chapter('I', 'The goal', Icons.emoji_events_outlined, _goal),
    _Chapter('II', 'The island', Icons.terrain_outlined, _island),
    _Chapter('III', 'Setting out', Icons.flag_outlined, _setup),
    _Chapter('IV', 'A turn', Icons.casino_outlined, _turn),
    _Chapter('V', 'Rolling a 7', Icons.front_hand_outlined, _seven),
    _Chapter('VI', 'Building', Icons.foundation, _building),
    _Chapter('VII', 'Lore cards', Icons.auto_stories_outlined, _lore),
    _Chapter('VIII', 'Awards', Icons.workspace_premium_outlined, _awards),
    _Chapter('IX', 'Expeditions', Icons.explore_outlined, _expeditions),
    _Chapter('X', 'Trading', Icons.swap_horiz, _trading),
    _Chapter('XI', 'Disasters', Icons.volcano_outlined, _disasters),
    _Chapter('XII', 'The Apocalypse', Icons.whatshot_outlined, _apocalypse),
    _Chapter('XIII', 'Advice for a first game', Icons.lightbulb_outline, _advice),
  ];
  late final keys = [for (final _ in chapters) GlobalKey()];
  final scroll = ScrollController();
  int current = 0;

  @override
  void initState() {
    super.initState();
    scroll.addListener(_track);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  /// Marks the chapter whose heading has passed the top of the page.
  void _track() {
    var at = 0;
    for (var i = 0; i < keys.length; i++) {
      final box = keys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      if (box.localToGlobal(Offset.zero).dy < 220) at = i;
    }
    if (at != current) setState(() => current = at);
  }

  void _go(int i) {
    final ctx = keys[i].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 420), curve: Curves.easeInOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // every chapter is built at once (not lazily), so the chapter list can jump to any of them
    final pages = SingleChildScrollView(
      controller: scroll,
      padding: EdgeInsets.fromLTRB(wide ? 40 : 18, 8, wide ? 40 : 18, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _titlePage(),
          for (var i = 0; i < chapters.length; i++)
            Padding(key: keys[i], padding: const EdgeInsets.only(top: 36), child: _chapterFrame(chapters[i])),
          const SizedBox(height: 30),
          const _Rule(),
          const SizedBox(height: 12),
          const Center(child: Text('May the storm spare your Home.', style: _small)),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 1180),
            margin: EdgeInsets.all(wide ? 22 : 0),
            decoration: BoxDecoration(
              color: _page,
              borderRadius: BorderRadius.circular(wide ? 18 : 0),
              border: Border.all(color: Look.bronzeDark),
              boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 40)],
              gradient: const RadialGradient(
                center: Alignment(0, -0.6),
                radius: 1.2,
                colors: [Color(0xFF231A11), _page],
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _topBar(context, wide),
                if (!wide) _chapterStrip(),
                Expanded(
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(width: 250, child: _chapterRail()),
                            Container(width: 1, color: Look.bronzeDark),
                            Expanded(
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: pages),
                              ),
                            ),
                          ],
                        )
                      : pages,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context, bool wide) => Container(
    padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Look.bronzeDark)),
    ),
    child: Row(
      children: [
        const Icon(Icons.menu_book, color: Look.bronze, size: 22),
        const SizedBox(width: 12),
        const Expanded(child: Text('THE BOOK OF THE ISLES', style: Look.label)),
        IconButton(
          tooltip: 'Close the book',
          icon: const Icon(Icons.close, color: _ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  Widget _chapterRail() => ListView(
    padding: const EdgeInsets.symmetric(vertical: 14),
    children: [
      for (var i = 0; i < chapters.length; i++)
        InkWell(
          onTap: () => _go(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: i == current ? Look.bronze : Colors.transparent, width: 3)),
              color: i == current ? Look.bronze.withValues(alpha: 0.08) : null,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  child: Text(
                    chapters[i].numeral,
                    style: TextStyle(fontFamily: 'Cinzel', color: i == current ? Look.bronze : _faint, fontSize: 13),
                  ),
                ),
                Expanded(
                  child: Text(
                    chapters[i].title,
                    style: TextStyle(color: i == current ? Look.parchment : _faint, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _chapterStrip() => SizedBox(
    height: 48,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        for (var i = 0; i < chapters.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              selected: i == current,
              onSelected: (_) => _go(i),
              label: Text(chapters[i].title),
              labelStyle: TextStyle(color: i == current ? Colors.black : _ink, fontSize: 12),
              selectedColor: Look.bronze,
              backgroundColor: const Color(0xFF241B12),
              side: const BorderSide(color: Look.bronzeDark),
              showCheckmark: false,
            ),
          ),
      ],
    ),
  );

  Widget _titlePage() => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      children: [
        const _Sprite('quarry_normal', height: 150),
        const SizedBox(height: 6),
        const Text(
          'Stormbound Isles',
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Cinzel', fontSize: 34, fontWeight: FontWeight.w800, color: Look.parchment),
        ),
        const SizedBox(height: 6),
        Text(
          'Build, trade and outlast the storm. ${Rules.minPlayers} to ${Rules.maxPlayers} players.',
          textAlign: TextAlign.center,
          style: _small.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 18),
        const _Rule(),
      ],
    ),
  );

  Widget _chapterFrame(_Chapter c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Look.bronze, width: 1.5),
              gradient: const RadialGradient(colors: [Color(0xFF3A2A16), Color(0xFF1A130C)]),
            ),
            child: Icon(c.icon, color: Look.bronze, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CHAPTER ${c.numeral}', style: Look.label.copyWith(fontSize: 11)),
                Text(c.title, style: _chapterTitle),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      c.build(),
    ],
  );

  // ---- Chapters --------------------------------------------------------------------------------

  Widget _goal() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _p(
        'Reach ${Rules.targetPoints} points. When someone does, that round becomes the final round: it is played to '
        'its end so everyone has had the same number of turns. Then the highest score wins; on a tie, whoever got '
        'there first.',
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _scoreTile('bunker_red', 'Bunker', Rules.bunkerPoints),
          _scoreTile('stronghold_red', 'Stronghold', Rules.strongholdPoints),
          _scoreIcon(Icons.workspace_premium, 'Each award', Rules.awardPoints),
          _scoreIcon(Icons.auto_stories, 'Ancient Relic card', 1),
        ],
      ),
    ],
  );

  Widget _island() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _p(
        'The island is ${Rules.terrainCounts.values.fold(0, (a, b) => a + b)} tiles. Each tile but the desert '
        'carries a number from 2 to 12 and gives one resource when its number is rolled.',
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 12, runSpacing: 12, children: [for (final t in Terrain.values) _terrainCard(t)]),
      const SizedBox(height: 14),
      _callout(
        Icons.casino_outlined,
        'Read the dots',
        'The dots under a number show how often it comes up: 6 and 8 have five dots and are rolled most; '
            '2 and 12 have one and are rare. There is never a 7 on a tile.',
      ),
      const SizedBox(height: 10),
      _callout(
        Icons.anchor,
        'Harbours',
        'Round the coast stand ${Rules.harbourGaps.length} harbours, each joined by two bridges to the corners it serves. '
            'Build on one of those corners to trade at its rate (chapter X).',
      ),
    ],
  );

  Widget _setup() => _steps([
    'Everyone places a Bunker on a free corner and a Tunnel touching it, starting with the LAST seat and going '
        'back to the first.',
    'Then everyone places a second Bunker and Tunnel the other way round: the first seat places twice in a row, '
        'the last seat places last. The first seat then starts the game, so nobody gets both the best spot and '
        'the first turn.',
    'Your first Bunker is your Home. No Apocalypse can destroy it.',
    'Your second Bunker gives you 1 of each resource from the tiles around it, so place it where you need a start.',
    'No Bunker may stand on a corner next to another building, now or ever.',
  ]);

  Widget _turn() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _steps([
        'Roll the two dice.',
        'Every tile with the rolled number produces: 1 resource for each Bunker on its corners, 2 for each Stronghold. '
            'Everyone collects, not just you.',
        'Then, in any order: build, trade, play one lore card, send your Expeditions and hold a Feast.',
        'End your turn. The next player rolls.',
      ]),
      const SizedBox(height: 10),
      _callout(
        Icons.timer_outlined,
        'Hand limit',
        'When a 7 is rolled, everyone holding more than ${Rules.handLimit} cards discards half of them, rounded down. '
            'If you do not choose within 30 seconds, the cards are chosen for you at random.',
      ),
    ],
  );

  Widget _seven() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(width: 110, child: _Sprite('totem', height: 120, zoom: 1.8)),
      const SizedBox(width: 14),
      Expanded(
        child: _p(
          'A 7 produces nothing. After the discards, whoever rolled it must move the totem to any other tile and '
          'take ${Rules.totemSteal} random resource from a rival of their choice who has a building on that tile.\n\n'
          'The totem never stops a tile from producing, but it calls the storm: when the next Flood or Volcano strikes, '
          'the tile under the totem is hit as well.',
        ),
      ),
    ],
  );

  Widget _building() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _costRow(
        'tunnel90_blue',
        BuildKind.tunnel,
        'Along a side, joined to your own building or Tunnel.',
        'Up to ${Rules.maxTunnels}',
      ),
      _costRow(
        'bunker_blue',
        BuildKind.bunker,
        'On a free corner your Tunnel reaches, with no building on a neighbouring corner.',
        'Up to ${Rules.maxBunkers}',
      ),
      _costRow(
        'stronghold_blue',
        BuildKind.stronghold,
        'Upgrades one of your Bunkers: it produces double and can send Expeditions.',
        'Up to ${Rules.maxStrongholds}',
      ),
      _extraRow(
        Icons.restaurant,
        'Feast',
        Rules.feastCost,
        'Once a turn: one of your Bunkers sends an Expedition, like a Stronghold (chapter IX).',
      ),
      _extraRow(
        Icons.inventory_2,
        'Food stores',
        Rules.storesCost,
        'Only once an Apocalypse is announced: shelter one building so it stands through it (chapter XII).',
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            const SizedBox(width: 96, child: Center(child: CardFace.lore(DevCard.relic, width: 52))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Lore card', style: _sub),
                  const SizedBox(height: 4),
                  BagChips(Rules.cardCost, size: 16),
                  const SizedBox(height: 4),
                  const Text('Draw the top card of the lore deck (chapter VII).', style: _small),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _lore() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _p(
        'Like development cards: buy them, keep them hidden, play at most one per turn and never on the turn you '
        'bought it. A Totem Call may be played before you roll.',
      ),
      const SizedBox(height: 10),
      for (final c in DevCard.values)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardFace.lore(c, width: 64),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(c.label, style: _sub)),
                        const SizedBox(width: 8),
                        Text('${c.count} in the deck', style: _small),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(c.text, style: _body),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _awards() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final a in Award.values)
        _callout(Icons.workspace_premium, '${a.label} · ${Rules.awardPoints} points', '${a.text}.'),
      const SizedBox(height: 6),
      _p(
        'A rival\'s building on a corner cuts your line of Tunnels there. The holder keeps an award on a tie: '
        'someone must do strictly better to take it.',
      ),
    ],
  );

  Widget _expeditions() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(width: 110, child: _Sprite('stronghold_gold', height: 110, zoom: 2.0)),
      const SizedBox(width: 14),
      Expanded(
        child: _p(
          'Once a turn, after rolling, each of your Strongholds may send an Expedition to one tile beside it and '
          'bring back what that tile makes right now: 1 normally, 2 while it is rich, nothing while a disaster has '
          'stopped it.\n\n'
          'A Feast (${Rules.feastCost}) lets one of your Bunkers send an Expedition too, once a turn: '
          'Wheat and Fish turned into exactly the card you need.',
        ),
      ),
    ],
  );

  Widget _trading() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _rate('${Rules.bankRate} : 1', 'With the bank', 'Any ${Rules.bankRate} alike for 1 of your choice'),
          _rate('${Rules.harbourRate} : 1', 'At a harbour', 'Any ${Rules.harbourRate} alike, once you build there'),
          _rate('${Rules.specialHarbourRate} : 1', 'At a special harbour', 'Its own resource only'),
        ],
      ),
      const SizedBox(height: 12),
      _p(
        'You may offer any trade to one player, several, or everyone. They are asked in turn and the first to accept '
        'takes it. Each can accept, decline or send a counter-offer, and you answer the same way: up to '
        '${Rules.maxCounters} counters per trade, then it is accept or decline. You can put up to '
        '${Rules.offersPerTurn} offers to the table in a turn.',
      ),
    ],
  );

  Widget _disasters() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(child: _Sprite('fields_flood', height: 130, zoom: 1.5)),
          const SizedBox(width: 8),
          const Expanded(child: _Sprite('forest_ash', height: 130, zoom: 1.5)),
        ],
      ),
      const SizedBox(height: 10),
      _p(
        'Every ${Rules.eventEvery} rounds a disaster strikes, announced one round before. A Flood swamps the whole '
        'coast. A Volcano erupts on one tile, likelier towards the middle, and hits it and every tile around it. '
        'Either one also hits the tile under the totem.',
      ),
      const SizedBox(height: 6),
      _p('A struck tile changes what it makes over the next 5 rounds:'),
      const SizedBox(height: 6),
      for (final x in Pattern.values) _patternRow(x),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Look.bronzeDark),
          borderRadius: BorderRadius.circular(10),
          color: Colors.black.withValues(alpha: 0.25),
        ),
        child: Table(
          columnWidths: const {0: FlexColumnWidth(1.2)},
          children: [
            const TableRow(
              children: [
                Text('', style: _small),
                Text('Flood', style: _sub),
                Text('Volcano', style: _sub),
              ],
            ),
            for (final r in Resource.values)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        ResourceIcon(r, size: 18),
                        const SizedBox(width: 6),
                        Text(r.label, style: _body),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(Rules.effects[EventKind.flood]![r]!.label, style: _body),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(Rules.effects[EventKind.volcano]![r]!.label, style: _body),
                  ),
                ],
              ),
          ],
        ),
      ),
    ],
  );

  Widget _apocalypse() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _p(
        'Instead of a disaster, the Apocalypse may come. It is never the first, grows likelier with every disaster '
        'that passes without one (+${Rules.apocalypseStep}% each, up to ${Rules.apocalypseCap}%), and has only a '
        '${Rules.apocalypseAgain}% chance to come twice in a row.',
      ),
      const SizedBox(height: 10),
      _callout(
        Icons.whatshot,
        'When it strikes',
        'Every Stronghold falls to a Bunker and every other Bunker is destroyed, except Homes and buildings guarded '
            'by a Storm Ward. Tunnels survive. The top bar always shows the chance of the next one.',
      ),
      _callout(
        Icons.inventory_2,
        'Food stores',
        'Once the Apocalypse is announced you have one round to prepare. Lay in food stores '
            '(${Rules.storesCost}) to shelter one building of your choice, as many times as you can pay.',
      ),
    ],
  );

  Widget _advice() => _steps([
    'Spread your Bunkers over different numbers and resources: one roll should not decide your game.',
    'Wheat and stone build Strongholds; wood and clay build Tunnels. Plan your first two Bunkers around what you want.',
    'Keep an eye on the Apocalypse chance and buy Storm Wards before it climbs; save Wheat and Fish for food stores.',
    'One card short? A Feast turns a Wheat and a Fish into the card a Bunker\'s tile makes.',
    'Don\'t sit on more than ${Rules.handLimit} cards: a 7 will cost you half.',
    'A harbour turns a pile of one resource into anything: build towards one that suits your tiles.',
  ]);

  // ---- Pieces of a page ------------------------------------------------------------------------

  Widget _extraRow(IconData icon, String title, Bag cost, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        SizedBox(
          width: 96,
          child: Center(child: Icon(icon, size: 40, color: Look.bronze)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _sub),
              const SizedBox(height: 4),
              BagChips(cost, size: 16),
              const SizedBox(height: 4),
              Text(text, style: _small),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _p(String text) => Text(text, style: _body);

  Widget _steps(List<String> steps) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < steps.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                margin: const EdgeInsets.only(right: 12, top: 1),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Look.bronze),
                ),
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(fontFamily: 'Cinzel', color: Look.bronze, fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(child: Text(steps[i], style: _body)),
            ],
          ),
        ),
    ],
  );

  Widget _callout(IconData icon, String title, String text) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: Look.bronze.withValues(alpha: 0.06),
      border: const Border(left: BorderSide(color: Look.bronze, width: 3)),
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Look.bronze, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _sub.copyWith(fontSize: 14)),
              const SizedBox(height: 3),
              Text(text, style: _body.copyWith(fontSize: 14)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _scoreTile(String sprite, String label, int points) =>
      _scoreBox(_Sprite(sprite, height: 70, zoom: 2.2), label, points);

  Widget _scoreIcon(IconData icon, String label, int points) =>
      _scoreBox(SizedBox(height: 70, child: Icon(icon, size: 40, color: Look.bronze)), label, points);

  Widget _scoreBox(Widget art, String label, int points) => Container(
    width: 150,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      border: Border.all(color: Look.bronzeDark),
      borderRadius: BorderRadius.circular(12),
      color: Colors.black.withValues(alpha: 0.25),
    ),
    child: Column(
      children: [
        art,
        const SizedBox(height: 6),
        Text(label, style: _small, textAlign: TextAlign.center),
        Text(
          '$points ${points == 1 ? 'point' : 'points'}',
          style: const TextStyle(
            fontFamily: 'Cinzel',
            color: Look.parchment,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _terrainCard(Terrain t) {
    final r = t.resource;
    return Container(
      width: 200,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: Look.terrain(t).withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(12),
        color: Colors.black.withValues(alpha: 0.25),
      ),
      child: Column(
        children: [
          _Sprite('${IslesArt.terrainKey(t)}_normal', height: 110),
          const SizedBox(height: 6),
          Row(
            children: [
              if (r != null) CardFace.resource(r, width: 30),
              if (r != null) const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.label, style: _sub.copyWith(fontSize: 14)),
                    Text(
                      '${r?.label ?? 'Nothing'} · ${Rules.terrainCounts[t]} ${Rules.terrainCounts[t] == 1 ? 'tile' : 'tiles'}',
                      style: _small,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _costRow(String sprite, BuildKind k, String where, String limit) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        SizedBox(width: 96, child: _Sprite(sprite, height: 80, zoom: 2.0)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(Look.buildName(k), style: _sub),
                  const SizedBox(width: 10),
                  Text(limit, style: _small),
                ],
              ),
              const SizedBox(height: 4),
              BagChips(Rules.cost(k), size: 16),
              const SizedBox(height: 4),
              Text(where, style: _small),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _rate(String rate, String title, String text) => Container(
    width: 200,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: Look.bronzeDark),
      borderRadius: BorderRadius.circular(12),
      color: Colors.black.withValues(alpha: 0.25),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          rate,
          style: const TextStyle(
            fontFamily: 'Cinzel',
            fontSize: 26,
            color: Look.parchment,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(title, style: _sub.copyWith(fontSize: 14)),
        const SizedBox(height: 2),
        Text(text, style: _small),
      ],
    ),
  );

  Widget _patternRow(Pattern x) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(width: 90, child: Text(x.label, style: _sub.copyWith(fontSize: 14))),
        for (final b in x.boxes)
          Container(
            width: 38,
            height: 30,
            margin: const EdgeInsets.only(right: 6),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              color: switch (b) {
                0 => const Color(0xFF3A1E18),
                2 => const Color(0xFF4A3A14),
                _ => const Color(0xFF26231E),
              },
              border: Border.all(
                color: switch (b) {
                  0 => const Color(0xFFB0473A),
                  2 => Look.bronze,
                  _ => Look.bronzeDark,
                },
              ),
            ),
            child: Text(
              '×$b',
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    ),
  );
}

/// One of the game's rendered sprites (a tile, a piece), fitted into [height].
class _Sprite extends StatelessWidget {
  const _Sprite(this.name, {required this.height, this.zoom = 1});
  final String name;
  final double height;

  /// How far to zoom in: the pieces are rendered small in a roomy frame.
  final double zoom;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: IslesArt.instance,
    builder: (context, _) {
      final s = IslesArt.instance.sprites[name];
      if (s == null) return SizedBox(height: height);
      final image = RawImage(image: s.image, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
      return SizedBox(
        height: height,
        child: zoom == 1
            ? image
            : ClipRect(
                child: Transform.scale(scale: zoom, alignment: const Alignment(0, 0.35), child: image),
              ),
      );
    },
  );
}

/// A bronze rule with a diamond at its middle, between parts of the book.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Container(height: 1, color: Look.bronzeDark)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Transform.rotate(angle: 0.785, child: Container(width: 8, height: 8, color: Look.bronze)),
      ),
      Expanded(child: Container(height: 1, color: Look.bronzeDark)),
    ],
  );
}
