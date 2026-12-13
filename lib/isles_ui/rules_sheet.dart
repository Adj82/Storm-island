/// The rules in brief, built from the rule numbers so it never goes out of date.
library;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'look.dart';

void showRulesSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Look.panel,
  // a readable column on a wide screen, not lines across the whole window
  constraints: const BoxConstraints(maxWidth: 760),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    side: BorderSide(color: Look.bronzeDark),
  ),
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.85,
    builder: (context, scroll) =>
        ListView(controller: scroll, padding: const EdgeInsets.all(20), children: const [_Rules()]),
  ),
);

class _Rules extends StatelessWidget {
  const _Rules();

  @override
  Widget build(BuildContext context) {
    const h = TextStyle(
      fontFamily: 'Cinzel',
      fontSize: 19,
      fontWeight: FontWeight.w700,
      color: Look.parchment,
      height: 2.2,
    );
    Widget p(String s) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(s));
    Widget cost(BuildKind k, String what) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(Look.buildIcon(k), size: 18),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            child: Text(Look.buildName(k), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          BagChips(Rules.cost(k), size: 15),
          const SizedBox(width: 10),
          Expanded(
            child: Text(what, style: const TextStyle(color: Colors.white60, fontSize: 12)),
          ),
        ],
      ),
    );
    String pattern(Pattern x) => '${x.label}: ${x.boxes.map((b) => '×$b').join(' ')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('THE RULES', style: Look.label),
        const Text(
          'How to play',
          style: TextStyle(fontFamily: 'Cinzel', fontSize: 28, fontWeight: FontWeight.w800, color: Look.parchment),
        ),
        const SizedBox(height: 10),
        p(
          'First to ${Rules.targetPoints} points wins, on your own turn. A Bunker is worth ${Rules.bunkerPoints}, '
          'a Stronghold ${Rules.strongholdPoints}, each award ${Rules.awardPoints}, and each Ancient Relic 1.',
        ),
        p(
          'Setup: everyone places 2 Bunkers, each with a Tunnel, going round and then back. '
          'Your first is your Home: no Apocalypse destroys it. Your second gives you 1 of each resource around it.',
        ),
        p(
          'Each turn: roll 2 dice. Every tile with that number gives its resource: 1 to each Bunker on its corners, '
          '2 to each Stronghold. A 7 gives nothing. Then build, trade and send Expeditions, and end your turn.',
        ),
        const Text('Rolling a 7: the totem', style: h),
        p(
          'Whoever rolls a 7 must first move the totem to any tile and take ${Rules.totemSteal} random resource from '
          'a rival of their choice with a building on that tile. The totem never stops a tile producing. '
          'First, everyone holding more than ${Rules.handLimit} cards discards half of them (rounded down).',
        ),
        const SizedBox(height: 8),
        const Text('Building', style: h),
        cost(BuildKind.tunnel, 'Connects to your buildings or Tunnels'),
        cost(BuildKind.bunker, 'On a corner by your Tunnel, no building next to it'),
        cost(BuildKind.stronghold, 'Upgrades one of your Bunkers'),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              const Icon(Icons.auto_stories, size: 18),
              const SizedBox(width: 8),
              const SizedBox(
                width: 92,
                child: Text('Lore card', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              BagChips(Rules.cardCost, size: 15),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('The top card of the lore deck', style: TextStyle(color: Colors.white60, fontSize: 12)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text('Lore cards', style: h),
        p(
          'Buy them like Catan\'s development cards. Play at most one a turn, and never on the turn you bought it. '
          'A Totem Call may be played before you roll.',
        ),
        for (final c in DevCard.values) p('${c.label} (${c.count} in the deck): ${c.text}'),
        const SizedBox(height: 8),
        const Text('Awards', style: h),
        for (final a in Award.values) p('${a.label}, ${Rules.awardPoints} points: ${a.text}.'),
        p(
          'A rival\'s building on a corner cuts a line of Tunnels. Whoever holds an award keeps it on a tie; '
          'someone must do strictly better to take it.',
        ),
        const SizedBox(height: 8),
        const Text('Expeditions', style: h),
        p(
          'Once a turn, after rolling, each Stronghold can send an Expedition to one tile next to it and bring back '
          'what that tile makes right now: 1 normally, 2 when rich, nothing when a disaster has stopped it.',
        ),
        const Text('Trading', style: h),
        p(
          'The bank swaps ${Rules.bankRate} of one resource for 1 of another. A building on a harbour corner '
          'improves that: ${Rules.harbourRate}:1 for anything, or ${Rules.specialHarbourRate}:1 for the resource on the harbour. '
          'You can also offer any trade to one player, several, or everyone: they are asked in turn and the first '
          'to accept takes it. They accept, decline or send back a counter-offer, '
          'and you answer that the same way: up to ${Rules.maxCounters} counters per trade, then it is accept or decline.',
        ),
        const Text('Disasters', style: h),
        p(
          'Every ${Rules.eventEvery} rounds a disaster strikes, announced one round before. '
          'A Flood hits the whole coast; a Volcano erupts on one tile (likelier towards the middle) and hits it and every tile around it. '
          'Either one also hits the tile where the totem stands when it strikes. '
          'Each changes what a tile makes over the next 5 rounds:',
        ),
        p('${pattern(Pattern.rich)}\n${pattern(Pattern.reborn)}\n${pattern(Pattern.shaken)}'),
        Table(
          columnWidths: const {0: FixedColumnWidth(90)},
          children: [
            const TableRow(
              children: [
                Text(''),
                Text('Flood', style: TextStyle(fontWeight: FontWeight.w700)),
                Text('Volcano', style: TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            for (final r in Resource.values)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [ResourceIcon(r, size: 16), const SizedBox(width: 4), Text(r.label)]),
                  ),
                  Text(Rules.effects[EventKind.flood]![r]!.label),
                  Text(Rules.effects[EventKind.volcano]![r]!.label),
                ],
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Text('The Apocalypse', style: h),
        p(
          'Instead of a disaster, the Apocalypse can come. It is never first, grows likelier with every disaster '
          'without one (+${Rules.apocalypseStep}% each, up to ${Rules.apocalypseCap}%), and has only a ${Rules.apocalypseAgain}% chance to come twice in a row. When it strikes, every Stronghold drops to a Bunker '
          'and every other Bunker is destroyed, except Homes and buildings guarded by a Storm Ward. Tunnels stay.',
        ),
      ],
    );
  }
}
