/// Colours, icons and small shared widgets for the new game's screens.
/// The palette is the board art's: storm-dark water and stone, bronze for what can be used,
/// ember for warnings, and the four player colours of the pieces.
library;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'art.dart';

/// A phone held sideways (or any short, wide window): screens squeeze their height here.
bool isShortScreen(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.height < 520 && s.width > s.height;
}

abstract final class Look {
  static const sea = Color(0xFF16242D);
  static const deepSea = Color(0xFF070D12);
  static const panel = Color(0xFF17130F);

  /// Worked bronze: borders, highlights, what can be used.
  static const bronze = Color(0xFFC8963E);
  static const bronzeDark = Color(0xFF5A4424);

  /// Pale parchment for text that should stand out.
  static const parchment = Color(0xFFEDE3CB);

  /// Embers: the likeliest rolls, warnings.
  static const ember = Color(0xFFFF9A3C);

  /// Red, blue, gold and ivory: the pieces' colours (see tools/art/isle_art.py).
  static const players = [Color(0xFFD8372B), Color(0xFF2F7FE0), Color(0xFFE3A21A), Color(0xFFE9E1CF)];
  static Color player(int p) => players[p % players.length];

  /// A dark panel edged in bronze, for cards and dialogs over the board.
  static BoxDecoration card({double radius = 14, double glow = 0}) => BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF1E1813), Color(0xFF110D0A)],
    ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: bronze.withValues(alpha: 0.5)),
    boxShadow: [
      const BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, 10)),
      if (glow > 0) BoxShadow(color: ember.withValues(alpha: glow), blurRadius: 40),
    ],
  );

  /// Small capitals spaced out, for labels above headings.
  static const label = TextStyle(fontFamily: 'Cinzel', fontSize: 13, letterSpacing: 3, color: bronze);

  static Color terrain(Terrain t) => switch (t) {
    Terrain.fields => const Color(0xFFD9B84E),
    Terrain.forest => const Color(0xFF2E7D32),
    Terrain.quarry => const Color(0xFF78858F),
    Terrain.fishery => const Color(0xFF2B8BB0),
    Terrain.clayPit => const Color(0xFFB8643C),
    Terrain.desert => const Color(0xFFE6D3A3),
  };

  static IconData terrainIcon(Terrain t) => switch (t) {
    Terrain.fields => Icons.grass,
    Terrain.forest => Icons.park,
    Terrain.quarry => Icons.landscape,
    Terrain.fishery => Icons.set_meal,
    Terrain.clayPit => Icons.layers,
    Terrain.desert => Icons.wb_sunny_outlined,
  };

  static IconData resourceIcon(Resource r) => switch (r) {
    Resource.wheat => Icons.grass,
    Resource.wood => Icons.park,
    Resource.stone => Icons.landscape,
    Resource.fish => Icons.set_meal,
    Resource.clay => Icons.layers,
  };

  static Color resource(Resource r) => switch (r) {
    Resource.wheat => const Color(0xFFFFD54F),
    Resource.wood => const Color(0xFF66BB6A),
    Resource.stone => const Color(0xFFB0BEC5),
    Resource.fish => const Color(0xFF4FC3F7),
    Resource.clay => const Color(0xFFFF8A65),
  };

  static IconData eventIcon(EventKind k) => switch (k) {
    EventKind.flood => Icons.flood,
    EventKind.volcano => Icons.volcano,
    EventKind.reckoning => Icons.dangerous,
  };

  static Color event(EventKind k) => switch (k) {
    EventKind.flood => const Color(0xFF4FC3F7),
    EventKind.volcano => const Color(0xFFFF7043),
    EventKind.reckoning => const Color(0xFFE040FB),
  };

  static IconData buildIcon(BuildKind k) => switch (k) {
    BuildKind.passage => Icons.linear_scale,
    BuildKind.inn => Icons.home,
    BuildKind.guildhall => Icons.castle,
  };

  static String buildName(BuildKind k) => switch (k) {
    BuildKind.passage => 'Passage',
    BuildKind.inn => 'Inn',
    BuildKind.guildhall => 'Guildhall',
  };
}

/// A player's seal: their colour in a bronze ring, their initial cut in it.
class Sigil extends StatelessWidget {
  const Sigil(this.player, this.name, {super.key, this.size = 72});
  final int player;
  final String name;
  final double size;

  /// The name's first letter; for a bot, its own name's (G for "Bot Gale"), not B for them all.
  String get _letter {
    final n = name.replaceFirst(RegExp('^Bot '), '').trim();
    return n.isEmpty ? '?' : n.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colour = Look.player(player);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [Color.lerp(colour, Colors.black, 0.25)!, Color.lerp(colour, Colors.black, 0.7)!],
        ),
        border: Border.all(color: Look.bronze, width: size * 0.05),
        boxShadow: [
          BoxShadow(color: colour.withValues(alpha: 0.45), blurRadius: size * 0.5),
          const BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Text(
        _letter,
        style: TextStyle(
          fontFamily: 'Cinzel',
          fontWeight: FontWeight.w800,
          fontSize: size * 0.46,
          height: 1,
          color: Look.parchment,
          shadows: const [Shadow(color: Colors.black, blurRadius: 6, offset: Offset(0, 2))],
        ),
      ),
    );
  }
}

class ResourceIcon extends StatelessWidget {
  const ResourceIcon(this.resource, {super.key, this.size = 18});
  final Resource resource;
  final double size;

  @override
  Widget build(BuildContext context) {
    final art = IslesArt.instance;
    return ListenableBuilder(
      listenable: art,
      builder: (context, _) {
        final s = art.sprites['res_${resource.name}'];
        if (s == null) return Icon(Look.resourceIcon(resource), size: size, color: Look.resource(resource));
        // the pictures have a margin round them: draw them a little larger than an icon
        return SizedBox.square(
          dimension: size,
          child: OverflowBox(
            maxWidth: size * 1.45,
            maxHeight: size * 1.45,
            child: RawImage(
              image: s.image,
              width: size * 1.45,
              height: size * 1.45,
              filterQuality: FilterQuality.medium,
            ),
          ),
        );
      },
    );
  }
}

/// A row of resource counts, like "2 Wood 1 Clay".
class BagChips extends StatelessWidget {
  const BagChips(this.bag, {super.key, this.size = 16, this.showZero = false, this.rates});

  final Bag bag;
  final double size;
  final bool showZero;

  /// Trade rates to show under each resource (4, 3 or 2), if any.
  final Map<Resource, int>? rates;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final r in Resource.values)
        if (showZero || bag[r] != 0) r,
    ];
    if (items.isEmpty) {
      return Text(
        'nothing',
        style: TextStyle(fontSize: size * 0.8, color: Colors.white54),
      );
    }
    return Wrap(
      spacing: size * 0.7,
      runSpacing: 4,
      children: [
        for (final r in items)
          Tooltip(
            message: rates == null ? r.label : '${r.label}: trade ${rates![r]} for 1',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ResourceIcon(r, size: size),
                    const SizedBox(width: 2),
                    Text(
                      '${bag[r]}',
                      style: TextStyle(fontSize: size * 0.9, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                if (rates != null)
                  Text(
                    '${rates![r]}:1',
                    style: TextStyle(
                      fontSize: size * 0.6,
                      color: rates![r]! < Rules.bankRate ? Look.bronze : Colors.white38,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Pick an amount of each resource, up to [max].
class BagPicker extends StatelessWidget {
  const BagPicker({super.key, required this.value, required this.onChanged, this.max});

  final Bag value;
  final Bag? max;
  final ValueChanged<Bag> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final r in Resource.values)
          Container(
            decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(18)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Step(
                  Icons.remove,
                  'Less ${r.label}',
                  value[r] > 0 ? () => onChanged(value.copy()..[r] = value[r] - 1) : null,
                ),
                ResourceIcon(r, size: 18),
                SizedBox(width: 18, child: Text('${value[r]}', textAlign: TextAlign.center)),
                _Step(
                  Icons.add,
                  'More ${r.label}',
                  max == null || value[r] < max![r] ? () => onChanged(value.copy()..[r] = value[r] + 1) : null,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A small + or − button for [BagPicker], narrower than an IconButton so five fit in a row.
class _Step extends StatelessWidget {
  const _Step(this.icon, this.tooltip, this.onTap);
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkResponse(
      onTap: onTap,
      radius: 16,
      child: SizedBox(
        width: 26,
        height: 34,
        child: Icon(icon, size: 15, color: onTap == null ? Colors.white24 : Colors.white70),
      ),
    ),
  );
}
