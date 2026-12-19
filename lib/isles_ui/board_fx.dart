/// Motion over the board: short animations for what just happened (a build, a harvest, the
/// totem's move, a disaster striking) and the storm's weather. Everything here is decoration
/// drawn over the still board: the board itself always shows the true state.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'art.dart';
import 'board.dart' show BoardLayout;
import 'look.dart';

/// What the board looked like, to tell what changed.
class BoardSnapshot {
  BoardSnapshot.of(Game g)
    : buildings = {for (final e in g.buildings.entries) e.key: (e.value.owner, e.value.guildhall)},
      warded = {
        for (final e in g.buildings.entries)
          if (e.value.warded) e.key,
      },
      homes = {
        for (final e in g.buildings.entries)
          if (e.value.home) e.key,
      },
      passages = Map.of(g.passages),
      totem = g.totem,
      effects = {for (final t in g.tiles.values) t.hex: t.effect},
      turn = (g.round, g.current),
      rolled = g.rolled,
      next = g.next,
      last = g.lastEvent,
      offer = g.offer,
      over = g.phase == Phase.over;

  final Map<Vertex, (int, bool)> buildings;

  /// The buildings a Storm Ward guards, and the Home Inns: what the Reckoning cannot touch.
  final Set<Vertex> warded, homes;
  final Map<Edge, int> passages;
  final Hex? totem;
  final Map<Hex, TileEffect?> effects;
  final (int, int) turn;
  final bool rolled;
  final Announcement? next;
  final bool over;

  /// The trade on the table, to tell when a new offer or counter-offer is made.
  final Offer? offer;

  /// The last disaster to strike, to tell when a new one does (the Reckoning changes no tile).
  final Announcement? last;

  bool _reckoningIn(Game g) => !identical(g.lastEvent, last) && g.lastEvent?.kind == EventKind.reckoning;

  /// What the Reckoning did to each building standing here (game.dart _strike): a Ward holds
  /// (and is spent), a Guildhall crumbles to an Inn, a Home Inn stands, any other Inn falls. In
  /// the order the storm strikes them: round the island (as the 3D board, disasters.js).
  List<ReckoningHit> get reckoningHits {
    final hits = [
      for (final MapEntry(key: v, value: (owner, guildhall)) in buildings.entries)
        ReckoningHit(
          v,
          owner,
          home: homes.contains(v),
          what: warded.contains(v)
              ? 'ward'
              : guildhall
              ? 'crumble'
              : homes.contains(v)
              ? 'home'
              : 'fall',
        ),
    ];
    double angle(ReckoningHit h) {
      final (x, z) = _world(h.at);
      return math.atan2(z, x);
    }

    return hits..sort((a, b) => angle(a).compareTo(angle(b)));
  }

  /// The sounds for going from [this] to [g]'s state: each a name in assets/sounds, a delay in
  /// seconds and a volume, timed with the animations [changesTo] makes.
  List<SoundCue> soundsTo(Game g) {
    final cues = <SoundCue>[];
    void cue(String name, double at, [double volume = 0.8]) => cues.add((name, at, volume));
    final built = g.buildings.entries.any((e) {
      final before = buildings[e.key];
      return before == null || (e.value.guildhall && !before.$2);
    });
    if (built || g.passages.keys.any((e) => !passages.containsKey(e))) cue('isles_build', 0);
    if (!_reckoningIn(g) && buildings.keys.any((v) => !g.buildings.containsKey(v))) cue('isles_ruin', 0.3);
    if (g.totem != totem && g.totem != null && totem != null) cue('isles_build', 0.2);
    final newRoll = g.rolled && (!rolled || turn != (g.round, g.current));
    if (g.dice case (final a, final b) when newRoll) {
      cue('isles_dice', 0);
      if (a + b == 7) {
        cue('isles_seven', 1.45);
      } else if (g.tiles.values.any(
        (t) =>
            t.number == a + b &&
            t.terrain.resource != null &&
            t.multiplier(g.round) > 0 &&
            t.hex.corners.any(g.buildings.containsKey),
      )) {
        cue('isles_harvest', 1.2);
      }
    }
    final struck = {
      for (final t in g.tiles.values)
        if (t.effect case final e? when !identical(e, effects[t.hex])) e.cause,
    };
    // the Flood: the swell, the wave breaking over the coast (1.75 s), the water draining; the
    // Volcano: the rumble, the crater blowing (0.6 s), and a thud as lava lands on the tiles
    if (struck.contains(EventKind.flood)) cue('isles_flood', 0, 0.85);
    if (struck.contains(EventKind.volcano)) {
      cue('isles_volcano', 0, 0.85);
      final crater = g.lastEvent?.kind == EventKind.volcano ? g.lastEvent?.crater : null;
      if (crater != null) {
        final hit = [
          for (final t in g.tiles.values)
            if (t.effect case final e? when !identical(e, effects[t.hex]) && t.hex != crater) t.hex,
        ];
        // (the crater's own tile is under the fountain, not a bomb) tiles landing together make one thud; a few at most
        var last = -1.0, n = 0;
        for (final (_, land) in volcanoLandings(crater, hit)..sort((a, b) => a.$2.compareTo(b.$2))) {
          if (land - last < 0.3 || n >= 4) continue;
          cue('isles_lava', land, 0.7 - 0.08 * n);
          last = land;
          n++;
        }
      }
    }
    if (g.offer != null && !identical(g.offer, offer)) cue('offer', 0);
    if (g.offer == null && offer != null && g.log.isNotEmpty && g.log.last.contains('accepts')) cue('deal', 0);
    if (_reckoningIn(g)) {
      // the storm gathering; then a bolt for each building, as it strikes (ReckoningFx,
      // disasters.js): a crack and a boom, or a ring where a shield turns it; the falling Inns
      cue('isles_storm', 0, 0.7);
      final hits = reckoningHits;
      final gap = hits.isEmpty ? 0.25 : math.min(0.25, 2.6 / hits.length);
      final loud = hits.length > 6 ? 0.55 : 0.75;
      for (var i = 0; i < hits.length; i++) {
        final at = 1.15 + i * gap, h = hits[i];
        final shielded = h.what == 'ward' || h.what == 'home';
        cue(
          shielded ? 'isles_shield' : (i.isEven ? 'isles_strike' : 'isles_strike2'),
          at,
          loud * (0.85 + 0.15 * ((i * 7) % 3) / 2),
        );
      }
      if (hits.isEmpty) {
        // only the sea is struck
        cue('isles_strike', 1.15, 0.45);
        cue('isles_strike2', 1.4, 0.4);
      }
      final falls = [
        for (var i = 0; i < hits.length; i++)
          if (hits[i].what == 'fall') 1.15 + i * gap,
      ];
      if (falls.isNotEmpty) {
        cue('isles_ruin', falls.first + 0.1, 0.6);
        if (falls.last - falls.first > 1.0) cue('isles_ruin', falls.last + 0.1, 0.5);
      }
    }
    if (g.next != null && next == null) cue('isles_thunder', 0.2);
    if (g.phase == Phase.over && !over) cue('win', 0.8);
    if (g.phase == Phase.play && turn.$2 != g.current && !newRoll) {
      cue('isles_turn', struck.isNotEmpty || _reckoningIn(g) ? 4.6 : 0);
    }
    return cues;
  }

  /// The animations for going from [this] to [g]'s state, starting at [now] seconds.
  List<Fx> changesTo(Game g, double now) {
    final fx = <Fx>[];
    for (final MapEntry(key: v, value: b) in g.buildings.entries) {
      final before = buildings[v];
      if (before == null || (b.guildhall && !before.$2)) {
        fx.add(BuildFx.corner(now, v, Look.player(b.owner), big: b.guildhall));
      }
    }
    for (final MapEntry(key: e, value: p) in g.passages.entries) {
      if (!passages.containsKey(e)) fx.add(BuildFx.side(now, e, Look.player(p)));
    }
    final reckoning = _reckoningIn(g);
    if (!reckoning) {
      for (final v in buildings.keys) {
        if (!g.buildings.containsKey(v)) fx.add(RuinFx(now + 0.3, v));
      }
    }
    if (g.totem != totem && g.totem != null) fx.add(TotemFx(now, totem, g.totem!));
    final newRoll = g.rolled && (!rolled || turn != (g.round, g.current));
    if (newRoll && g.dice != null) {
      final sum = g.dice!.$1 + g.dice!.$2;
      // a 7 is called out over the table once the dice settle (no flash over the board)
      if (sum != 7) {
        var i = 0;
        for (final t in g.tiles.values) {
          final r = t.terrain.resource;
          if (t.number != sum || r == null) continue;
          final m = t.multiplier(g.round);
          final gains = [
            for (final v in t.hex.corners)
              if (g.buildings[v] case final b?)
                if ((b.guildhall ? 2 : 1) * m > 0) (v, b.owner, (b.guildhall ? 2 : 1) * m),
          ];
          fx.add(HarvestFx(now + 0.9 + i * 0.3, t.hex, r, gains, m));
          i++;
        }
      }
    }
    // A disaster, played out as on the 3D board (disasters.js), on the same timeline.
    final struck = [
      for (final t in g.tiles.values)
        if (t.effect case final e? when !identical(e, effects[t.hex])) t,
    ];
    final crater = g.lastEvent?.kind == EventKind.volcano ? g.lastEvent?.crater : null;
    if (struck.isNotEmpty && struck.first.effect!.cause == EventKind.flood) {
      // the sky darkens, a wave rolls in from the sea and breaks over the coast; the water floods
      // the struck tiles (later further inland) and drains
      fx
        ..add(FlashFx(now, const Color(0xFF07111C), 0.32, 4.6))
        ..add(SurgeFx(now));
      for (final t in struck) {
        final (x, z) = _hexWorld(t.hex);
        final inland = math.max(0.0, 3.6 - (math.sqrt(x * x + z * z) + 0.87)) * 0.45;
        fx.add(StrikeFx(now + 1.75 + inland, t.hex, EventKind.flood, rich: t.multiplier(g.round) == 2));
      }
    } else if (struck.isNotEmpty && crater != null) {
      // the crater blows; lava lands on each struck tile in turn, nearest first
      final lands = volcanoLandings(crater, [for (final t in struck) t.hex]);
      for (var i = 0; i < struck.length; i++) {
        final t = struck[i];
        fx.add(StrikeFx(now + lands[i].$2, t.hex, EventKind.volcano, rich: t.multiplier(g.round) == 2));
      }
      fx
        ..add(FlashFx(now, const Color(0xFF1C0A04), 0.28, 4.6))
        ..add(EruptionFx(now, crater, lands));
    }
    if (reckoning) {
      // a violet storm; lightning strikes each building in turn
      final hits = reckoningHits;
      final gap = hits.isEmpty ? 0.25 : math.min(0.25, 2.6 / hits.length);
      for (var i = 0; i < hits.length; i++) {
        hits[i].time = 1.15 + i * gap;
        if (hits[i].what == 'fall') fx.add(RuinFx(now + hits[i].time + 0.05, hits[i].at));
      }
      fx.add(ReckoningFx(now, hits, (hits.isEmpty ? 1.15 : hits.last.time) + 2.4));
    }
    if (g.next != null && next == null) fx.add(FlashFx(now, Look.event(g.next!.kind), 0.12, 0.9));
    return fx;
  }
}

/// One animation, [duration] seconds long from [start].
abstract class Fx {
  Fx(this.start, this.duration);
  final double start, duration;

  bool done(double now) => now > start + duration;

  /// Paints at [t] (0 to 1 through the animation); not called before [start].
  void paint(Canvas c, BoardLayout l, Size size, double t);
}

double _easeOut(double t) => 1 - math.pow(1 - t, 3).toDouble();
double _bump(double t, double fadeIn, double fadeOut) =>
    (t < fadeIn ? t / fadeIn : 1.0) * (t > 1 - fadeOut ? (1 - t) / fadeOut : 1.0);

/// A new building or passage: a ring of its owner's colour and a puff of dust.
class BuildFx extends Fx {
  BuildFx.corner(double start, Vertex this.vertex, this.colour, {this.big = false}) : edge = null, super(start, 1.7);
  BuildFx.side(double start, Edge this.edge, this.colour) : vertex = null, big = false, super(start, 1.4);

  final Vertex? vertex;
  final Edge? edge;
  final Color colour;
  final bool big;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final e = _easeOut(t);
    if (edge case final side?) {
      final ends = side.ends;
      final a = l.corner(ends[0]), b = l.corner(ends[1]);
      final mid = (a + b) / 2;
      final half = (b - a) * 0.4 * e;
      c.drawLine(
        mid - half,
        mid + half,
        Paint()
          ..color = colour.withValues(alpha: (1 - t) * 0.9)
          ..strokeWidth = u * 0.14 * (1 - t * 0.5)
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.06),
      );
      return;
    }
    final at = l.corner(vertex!);
    final r = u * (0.12 + (big ? 0.6 : 0.45) * e);
    final ring = Rect.fromCenter(center: at, width: r * 2, height: r * 2 * l.squash);
    c
      ..drawOval(
        ring,
        Paint()
          ..color = colour.withValues(alpha: (1 - t) * 0.95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.05 * (1 - t) + 1
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.02),
      )
      ..drawCircle(
        at + l.lift(0.15),
        u * 0.25 * (1 - t),
        Paint()
          ..color = Colors.white.withValues(alpha: math.max(0, 1 - t * 3) * 0.7)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.08),
      );
    // dust thrown out along the ground
    for (var i = 0; i < 9; i++) {
      final a = i / 9 * math.pi * 2 + 0.4;
      final d = u * (0.1 + 0.32 * e);
      final p = at + Offset(math.cos(a) * d, math.sin(a) * d * l.squash) + l.lift(0.05 * math.sin(t * math.pi));
      c.drawCircle(
        p,
        u * (0.025 + 0.04 * t),
        Paint()
          ..color = const Color(0xFF8A7D6B).withValues(alpha: (1 - t) * 0.55)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.02),
      );
    }
  }
}

/// A tile producing on a roll: its plaque flares and each building's share rises from it.
class HarvestFx extends Fx {
  HarvestFx(double start, this.hex, this.resource, this.gains, this.multiplier) : super(start, 3.2);

  final Hex hex;
  final Resource resource;
  final List<(Vertex, int, int)> gains;
  final int multiplier;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final plaque = l.onHex(hex, 0, 0.3);
    final flare = math.max(0.0, 1 - t * 2.5);
    if (flare > 0) {
      final colour = multiplier == 0 ? const Color(0xFF7A7A88) : const Color(0xFFFFC870);
      final r = u * (0.25 + 0.35 * (1 - flare));
      c.drawOval(
        Rect.fromCenter(center: plaque, width: r * 2, height: r * 2 * l.squash),
        Paint()
          ..color = colour.withValues(alpha: flare * 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.05
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.04),
      );
    }
    for (var i = 0; i < gains.length; i++) {
      final (v, owner, n) = gains[i];
      final local = ((t * duration - i * 0.1) / (duration - 0.3)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final from = l.corner(v) + l.lift(0.25);
      final at = from + Offset(0, -u * 0.75 * _easeOut(local));
      final alpha = _bump(local, 0.12, 0.3);
      _token(
        c,
        at,
        u,
        Look.resourceIcon(resource),
        Look.resource(resource),
        '+$n',
        Look.player(owner),
        alpha,
        resourceName: 'res_${resource.name}',
      );
    }
  }
}

/// A small floating token: an icon and a label on a dark chip edged in [edge].
void _token(
  Canvas c,
  Offset at,
  double u,
  IconData icon,
  Color iconColour,
  String label,
  Color edge,
  double alpha, {
  String? resourceName,
}) {
  final h = u * 0.3;
  final picture = IslesArt.instance.sprites[resourceName];
  final iconTp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: h * 0.78,
        color: iconColour.withValues(alpha: alpha),
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final textTp = TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(
        fontFamily: 'Cinzel',
        fontWeight: FontWeight.w800,
        fontSize: h * 0.62,
        color: Look.parchment.withValues(alpha: alpha),
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = iconTp.width + textTp.width + h * 0.55;
  final r = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: w, height: h), Radius.circular(h / 2));
  c
    ..drawRRect(
      r.inflate(h * 0.12),
      Paint()
        ..color = edge.withValues(alpha: alpha * 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.25),
    )
    ..drawRRect(r, Paint()..color = const Color(0xFF15110D).withValues(alpha: alpha * 0.92))
    ..drawRRect(
      r,
      Paint()
        ..color = edge.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * 0.08,
    );
  final x0 = at.dx - w / 2 + h * 0.22;
  if (picture != null) {
    final d = h * 1.25;
    c.drawImageRect(
      picture.image,
      Offset.zero & Size(picture.image.width.toDouble(), picture.image.height.toDouble()),
      Rect.fromCenter(center: Offset(x0 + iconTp.width / 2, at.dy), width: d, height: d),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
  } else {
    iconTp.paint(c, Offset(x0, at.dy - iconTp.height / 2));
  }
  textTp.paint(c, Offset(x0 + iconTp.width + h * 0.1, at.dy - textTp.height / 2));
}

/// The totem leaping to its new tile, trailing spirit-light.
class TotemFx extends Fx {
  TotemFx(double start, this.from, this.to) : super(start, 2.0);
  final Hex? from;
  final Hex to;

  static const _spirit = Color(0xFF4DFFD2);

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final end = l.onHex(to, -0.42, -0.28);
    final start = from == null ? end + Offset(0, -u * 2) : l.onHex(from!, -0.42, -0.28);
    final fly = _easeOut((t / 0.6).clamp(0.0, 1.0));
    for (var i = 0; i < 12; i++) {
      final k = (fly - i * 0.035).clamp(0.0, 1.0);
      final p = Offset.lerp(start, end, k)! + Offset(0, -u * 1.1 * math.sin(k * math.pi));
      c.drawCircle(
        p,
        u * (0.06 - i * 0.004),
        Paint()
          ..color = _spirit.withValues(alpha: (1 - i / 12) * (1 - t) * 0.9)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.04),
      );
    }
    if (t > 0.45) {
      final k = (t - 0.45) / 0.55;
      final r = u * (0.15 + 0.7 * _easeOut(k));
      c.drawOval(
        Rect.fromCenter(center: end, width: r * 2, height: r * 2 * l.squash),
        Paint()
          ..color = _spirit.withValues(alpha: (1 - k) * 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.05
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03),
      );
    }
  }
}

/// A building the Reckoning strikes: what happens to it ('fall', 'crumble', or a shield turns
/// the bolt: 'ward', 'home'), and when (seconds into the storm).
class ReckoningHit {
  ReckoningHit(this.at, this.owner, {required this.home, required this.what});
  final Vertex at;
  final int owner;
  final bool home;
  final String what;
  double time = 0;
}

const _sqrt3 = 1.7320508075688772;

/// A sound to play: its name in assets/sounds, the delay in seconds, the volume (0..1).
typedef SoundCue = (String name, double delay, double volume);

/// The sounds a disaster of [kind] makes when it strikes ([BoardSnapshot.soundsTo]).
List<String> disasterSounds(EventKind kind) => switch (kind) {
  EventKind.flood => ['isles_flood'],
  EventKind.volcano => ['isles_volcano', 'isles_lava'],
  EventKind.reckoning => ['isles_storm', 'isles_strike', 'isles_strike2', 'isles_shield', 'isles_ruin'],
};

/// When the Volcano's lava lands on each of [tiles], in seconds after it strikes (as the 3D
/// board, disasters.js): the further from [crater], the later.
List<(Hex, double)> volcanoLandings(Hex crater, List<Hex> tiles) {
  final (cx, cz) = _hexWorld(crater);
  return [
    for (final h in tiles)
      if (_hexWorld(h) case (final x, final z))
        (h, 1.5 + 0.4 * math.min(math.sqrt((x - cx) * (x - cx) + (z - cz) * (z - cz)), 3.5)),
  ];
}

/// A hex's centre and a corner in world units (as [BoardLayout] and the 3D board place them).
(double, double) _hexWorld(Hex h) => (_sqrt3 * (h.q + h.r / 2), 1.5 * h.r);
(double, double) _world(Vertex v) {
  final (ax, az) = _hexWorld(v.a);
  final (bx, bz) = _hexWorld(v.b);
  final (cx, cz) = _hexWorld(v.c);
  return ((ax + bx + cx) / 3, (az + bz + cz) / 3);
}

/// A disaster reaching a tile. A Flood: the water rushes in from the sea's side behind a line of
/// foam, lies on the land and drains. A Volcano: the lava lands, the ground flares and cools,
/// embers splash. A tile left making double glints with gold as it settles.
class StrikeFx extends Fx {
  StrikeFx(double start, this.hex, this.cause, {this.rich = false})
    : super(start, cause == EventKind.flood ? 2.6 : 2.4);
  final Hex hex;
  final EventKind cause;
  final bool rich;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final centre = l.hex(hex);
    final shape = Path()..addPolygon(l.outline(hex), true);
    final s = t * duration;
    if (cause == EventKind.flood) {
      // from the sea's side: away from the island's middle (from below for the middle tile)
      var d = centre - l.center;
      d = d.distance < 1 ? const Offset(0, 1) : d / d.distance;
      final across = Offset(-d.dy, d.dx);
      final r = u * 1.05;
      final rise = _easeOut((s / 0.4).clamp(0.0, 1.0));
      final body = 1 - ((s - 1.1) / 1.0).clamp(0.0, 1.0);
      final crest = centre + d * (r - 2 * r * rise);
      c
        ..save()
        ..clipPath(shape);
      if (body > 0) {
        final water = Path()
          ..addPolygon([
            crest + across * r * 1.3,
            crest - across * r * 1.3,
            crest - across * r * 1.3 + d * r * 3,
            crest + across * r * 1.3 + d * r * 3,
          ], true);
        c
          ..drawPath(water, Paint()..color = const Color(0xFF081820).withValues(alpha: 0.6 * body))
          ..drawPath(
            water,
            Paint()
              ..blendMode = BlendMode.screen
              ..shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF7896AA).withValues(alpha: 0.26 * body),
                  const Color(0x00000000),
                ],
              ).createShader(shape.getBounds()),
          );
        // the foam at its edge while it runs in
        final foam = (1 - ((s - 0.3) / 0.5).clamp(0.0, 1.0)) * body;
        if (foam > 0) {
          final line = Path();
          for (var k = 0; k <= 18; k++) {
            final p = crest + across * r * (1.3 - 2.6 * k / 18) + d * (u * 0.035 * math.sin(k * 1.7 + s * 12));
            k == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
          }
          c.drawPath(
            line,
            Paint()
              ..color = const Color(0xFFE8F4FA).withValues(alpha: 0.6 * foam)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.06
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03),
          );
        }
        // ripples while it lies
        for (var i = 0; i < 2; i++) {
          final k = ((s - 0.4 - i * 0.3) / 1.0).clamp(0.0, 1.0);
          if (k <= 0 || k >= 1) continue;
          final rr = u * (0.15 + 0.6 * k);
          c.drawOval(
            Rect.fromCenter(center: centre, width: rr * 2, height: rr * 2 * l.squash),
            Paint()
              ..color = const Color(0xFFD5F4FF).withValues(alpha: (1 - k) * 0.25 * body)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.02,
          );
        }
      }
      c.restore();
    } else {
      // the ground flares from below where the lava lands, then cools
      final heat = s < 0.08 ? s / 0.08 : math.exp(-(s - 0.08) * 1.5);
      final glow = Rect.fromCenter(center: centre, width: u * 1.9, height: u * 1.9 * l.squash);
      c
        ..save()
        ..clipPath(shape)
        ..drawOval(
          glow,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [
                const Color(0xFFFF8A2A).withValues(alpha: 0.6 * heat),
                const Color(0xFFB0200A).withValues(alpha: 0.28 * heat),
                const Color(0x00B0200A),
              ],
            ).createShader(glow),
        )
        ..restore();
      // embers thrown up as it lands
      final rnd = math.Random(hex.hashCode);
      final k = (s / 1.1).clamp(0.0, 1.0);
      for (var i = 0; i < 16; i++) {
        final a = rnd.nextDouble() * math.pi * 2, sp = 0.3 + rnd.nextDouble() * 0.6, up = 0.6 + rnd.nextDouble() * 0.8;
        if (k >= 1) continue;
        final p =
            centre +
            Offset(math.cos(a) * sp * k * u, math.sin(a) * sp * k * u * l.squash) +
            l.lift(up * 4 * k * (1 - k) * 0.35);
        c.drawCircle(
          p,
          u * 0.022,
          Paint()
            ..color = Color.lerp(const Color(0xFFFFE08A), const Color(0xFFFF4A10), k)!.withValues(alpha: 1 - k)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.01),
        );
      }
    }
    if (rich) {
      // a band of gold light sweeping across as it settles: this tile makes double
      final g = ((s - (duration - 0.75)) / 0.65).clamp(0.0, 1.0);
      if (g > 0 && g < 1) {
        final box = shape.getBounds();
        final x = box.left - box.width * 0.4 + box.width * 1.8 * g, w = u * 0.3, lean = box.height * 0.45;
        final band = Path()
          ..addPolygon([
            Offset(x, box.top),
            Offset(x + w, box.top),
            Offset(x + w - lean, box.bottom),
            Offset(x - lean, box.bottom),
          ], true);
        c
          ..save()
          ..clipPath(shape)
          ..drawPath(
            band,
            Paint()
              ..blendMode = BlendMode.plus
              ..color = const Color(0xFFFFD37A).withValues(alpha: 0.32 * math.sin(math.pi * g))
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.06),
          )
          ..restore();
      }
    }
  }
}

/// A Flood: a wave rising out at sea all round the island, rolling in and breaking over its coast
/// in spray.
class SurgeFx extends Fx {
  SurgeFx(double start) : super(start, 2.5);

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final s = t * duration;
    if (s >= 0.45 && s < 1.9) {
      final k = ((s - 0.45) / 1.3).clamp(0.0, 1.0);
      final r = u * (4.35 + 3.8 * (1 - math.pow(k, 1.7)));
      final h = 0.25 + 0.75 * math.pow(k, 1.4);
      final fade = ((s - 0.45) / 0.35).clamp(0.0, 1.0) * (1 - ((s - 1.75) / 0.15).clamp(0.0, 1.0));
      Rect oval(double rr) => Rect.fromCenter(center: l.center, width: rr * 2, height: rr * 2 * l.squash);
      // the swell's dark body, widening as it rises
      c.drawOval(
        oval(r + u * 0.25 * h),
        Paint()
          ..color = const Color(0xFF02070B).withValues(alpha: 0.75 * fade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * (0.3 + 0.55 * h)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.12),
      );
      // its face catching the light, and the foam along its crest: broken, uneven, rolling
      c.drawOval(
        oval(r - u * 0.02),
        Paint()
          ..color = const Color(0xFF2E5266).withValues(alpha: 0.45 * h * fade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * (0.1 + 0.12 * h)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.05),
      );
      const n = 30;
      for (var i = 0; i < n; i++) {
        final a = (i + 0.6 * FxPainter._hash(i + 5)) / n * math.pi * 2;
        final sweep = math.pi * 2 / n * (0.7 + 1.1 * FxPainter._hash(i));
        final wobble = math.sin(i * 2.7 + s * 5) * u * 0.035;
        final lift = 0.35 + 0.65 * FxPainter._hash(i + 17);
        c.drawArc(
          oval(r - u * (0.1 + 0.06 * h) + wobble),
          a,
          sweep,
          false,
          Paint()
            ..color = const Color(0xFFE4F0F5).withValues(alpha: 0.6 * h * lift * fade)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * (0.02 + 0.05 * h * lift)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.025),
        );
      }
    }
    // spray thrown up all round the coast as it breaks
    if (s > 1.7) {
      final k = ((s - 1.7) / 0.8).clamp(0.0, 1.0);
      final rnd = math.Random(7);
      for (var i = 0; i < 80; i++) {
        final a = rnd.nextDouble() * math.pi * 2, rr = u * (4.05 + rnd.nextDouble() * 0.5), up = 0.4 + rnd.nextDouble();
        final p = l.center + Offset(math.cos(a) * rr, math.sin(a) * rr * l.squash) + l.lift(up * 4 * k * (1 - k) * 0.4);
        c.drawCircle(
          p,
          u * (0.04 + 0.1 * k),
          Paint()
            ..color = const Color(0xFFDCE8EE).withValues(alpha: 0.5 * (1 - k))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.05),
        );
      }
    }
  }
}

/// The Reckoning: the sky darkens to violet and a wheel of cloud turns round the island;
/// lightning strikes each building in turn (an Inn falls, a Guildhall's upper floor crumbles,
/// a shield of light turns it from a Home Inn or a Warded building); then the storm lifts.
class ReckoningFx extends Fx {
  ReckoningFx(double start, this.hits, double end) : super(start, end);
  final List<ReckoningHit> hits;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final s = t * duration;
    final storm = (s / 1.0).clamp(0.0, 1.0) * (1 - ((s - (duration - 1.6)) / 1.2).clamp(0.0, 1.0));
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF12061E).withValues(alpha: 0.42 * storm));
    _cloudWheel(c, l, s, storm, 0.55);
    for (final h in hits) {
      final k = s - h.time;
      if (k < -0.02 || k > 0.9) continue;
      final ground = l.corner(h.at);
      final shielded = h.what == 'ward' || h.what == 'home';
      if (k < 0.3) {
        final f = k < 0.07 ? 1.0 : (k < 0.12 ? 0.35 : (k < 0.2 ? 0.9 : 0.9 * (1 - (k - 0.2) / 0.1)));
        c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFE6DAFF).withValues(alpha: 0.09 * f));
        final to = ground + l.lift(shielded ? 0.45 : 0.2);
        final rnd = math.Random(h.at.hashCode + (k > 0.12 ? 1 : 0));
        final bolt = Path()..moveTo(to.dx + (rnd.nextDouble() - 0.5) * u * 2, 0);
        for (var i = 1; i <= 12; i++) {
          final y = to.dy * i / 12, jitter = (1 - i / 12) * u * 0.35;
          final x = i == 12
              ? to.dx
              : to.dx + (rnd.nextDouble() - 0.5) * jitter * 2 + (bolt.getBounds().left - to.dx) * (1 - i / 12) * 0.3;
          bolt.lineTo(x, y);
        }
        c
          ..drawPath(
            bolt,
            Paint()
              ..color = const Color(0xFF8A5CFF).withValues(alpha: 0.5 * f)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.12
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.08),
          )
          ..drawPath(
            bolt,
            Paint()
              ..color = const Color(0xFFF6F0FF).withValues(alpha: f)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.025,
          );
      }
      if (k < 0) continue;
      if (shielded) {
        // the shield: a dome of light over it, gold over a Home Inn, ward-blue over a Ward
        final g = (1 - k / 0.9).clamp(0.0, 1.0);
        final colour = h.what == 'home' ? const Color(0xFFFFCF5A) : const Color(0xFF9FD8FF);
        final r = u * (0.3 + 0.06 * _easeOut((k / 0.15).clamp(0.0, 1.0)));
        c
          ..drawArc(
            Rect.fromCenter(center: ground, width: r * 2, height: r * 2.2),
            math.pi,
            math.pi,
            false,
            Paint()
              ..color = colour.withValues(alpha: 0.9 * g)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.035
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.025),
          )
          ..drawOval(
            Rect.fromCenter(center: ground, width: r * 2, height: r * 2 * l.squash * 0.6),
            Paint()
              ..color = colour.withValues(alpha: 0.55 * g)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.025,
          );
        // sparks glancing off its top
        final rnd = math.Random(h.at.hashCode);
        final kk = (k / 0.5).clamp(0.0, 1.0);
        for (var i = 0; i < 10 && kk < 1; i++) {
          final a = rnd.nextDouble() * math.pi * 2, sp = 0.3 + rnd.nextDouble() * 0.5;
          final p =
              ground +
              l.lift(0.45) +
              Offset(math.cos(a) * sp * kk * u, math.sin(a) * sp * kk * u * 0.6 + kk * kk * u * 0.4);
          c.drawCircle(p, u * 0.02, Paint()..color = colour.withValues(alpha: 1 - kk));
        }
      } else if (h.what == 'crumble') {
        // dust off its upper floor
        for (var i = 0; i < 5; i++) {
          final kk = ((k - i * 0.05) / 0.85).clamp(0.0, 1.0);
          if (kk <= 0 || kk >= 1) continue;
          final p = ground + l.lift(0.35 + kk * 0.3) + Offset(u * 0.22 * math.sin(i * 2.1) * kk, 0);
          c.drawCircle(
            p,
            u * (0.08 + 0.16 * kk),
            Paint()
              ..color = const Color(0xFF8A8078).withValues(alpha: (1 - kk) * 0.45)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.07),
          );
        }
      }
    }
  }
}

/// Storm cloud turning slowly round the island (the Reckoning, and its warning). [strength] 0..1.
void _cloudWheel(Canvas c, BoardLayout l, double s, double strength, double alpha) {
  if (strength <= 0) return;
  final u = l.unit;
  for (var i = 0; i < 14; i++) {
    final a = i / 14 * math.pi * 2 + s * 0.12 + (i % 3) * 0.3;
    final r = u * (5.6 + (i % 3) * 0.9);
    final at = l.center + Offset(math.cos(a) * r, math.sin(a) * r * l.squash);
    final box = Rect.fromCenter(center: at, width: u * (2.6 + (i % 4) * 0.5), height: u * (1.1 + (i % 2) * 0.4));
    c.drawOval(
      box,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF1C1028).withValues(alpha: alpha * strength),
            const Color(0x001C1028),
          ],
        ).createShader(box),
    );
  }
}

/// The crater blowing: its cracks glowing, a fountain of lava, a column of smoke lit from below,
/// and lava bombs arcing out to land on each struck tile ([lands]: each tile and the second it is
/// hit, as [StrikeFx] flares it).
class EruptionFx extends Fx {
  EruptionFx(double start, this.crater, this.lands) : super(start, 4.4);
  final Hex crater;
  final List<(Hex, double)> lands;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final s = t * duration;
    final vent = l.hex(crater);
    // the crater's glow: building, blowing, cooling
    final g = (s / 0.6).clamp(0.0, 1.0) * (1 - ((s - 3.0) / 1.4).clamp(0.0, 1.0));
    final glare = Rect.fromCenter(center: vent, width: u * 1.6, height: u * 1.6 * l.squash);
    c.drawOval(
      glare,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF7A1A).withValues(alpha: 0.55 * g),
            const Color(0x00FF7A1A),
          ],
        ).createShader(glare),
    );
    // the shockwave as it blows
    final w = ((s - 0.6) / 0.3).clamp(0.0, 1.0);
    if (w > 0 && w < 1) {
      final r = u * (0.2 + 2.6 * _easeOut(w));
      c.drawOval(
        Rect.fromCenter(center: vent, width: r * 2, height: r * 2 * l.squash),
        Paint()
          ..color = const Color(0xFFFFB35C).withValues(alpha: (1 - w) * 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.05 * (1 - w)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.02),
      );
    }
    // smoke climbing out of the vent, lit orange near it
    final smoke = math.Random(crater.hashCode);
    for (var i = 0; i < 14; i++) {
      final spread = smoke.nextDouble() - 0.5;
      final born = 0.6 + i * 0.2;
      final k = ((s - born) / 2.6).clamp(0.0, 1.0);
      if (k <= 0 || k >= 1) continue;
      final at = vent + Offset(spread * u * 0.9 * k + u * 0.35 * k * k, -u * (0.3 + 2.6 * _easeOut(k)));
      final r = u * (0.2 + 0.75 * k);
      final a = 0.55 * math.sin(math.pi * math.min(1.0, k * 1.2)) * (1 - k * 0.4);
      c.drawCircle(
        at,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Color.lerp(const Color(0xFF8A3A16), const Color(0xFF4A4240), k)!.withValues(alpha: a),
              const Color(0x004A4240),
            ],
          ).createShader(Rect.fromCircle(center: at, radius: r)),
      );
    }
    // the fountain
    final spray = math.Random(crater.hashCode + 1);
    for (var i = 0; i < 40; i++) {
      final born = 0.6 + spray.nextDouble() * 1.2, life = 0.9 + spray.nextDouble() * 0.4;
      final a = spray.nextDouble() * math.pi * 2, sp = spray.nextDouble() * 0.35, up = 1.4 + spray.nextDouble() * 0.9;
      final k = (s - born) / life;
      if (k <= 0 || k >= 1) continue;
      final p =
          vent +
          Offset(math.cos(a) * sp * k * u, math.sin(a) * sp * k * u * l.squash) +
          l.lift(up * 4 * k * (1 - k) * 0.6);
      final hot = Color.lerp(const Color(0xFFFFF0B0), const Color(0xFFD8300A), k)!;
      c.drawCircle(
        p,
        u * 0.03,
        Paint()
          ..color = hot.withValues(alpha: 0.95)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.012),
      );
    }
    // the bombs, each arcing out to its tile, trailing sparks
    for (final (h, land) in lands) {
      if (h == crater) continue;
      final to = l.hex(h);
      final d = (to - vent).distance / u;
      final flight = 0.85 + 0.08 * d;
      final k = (s - (land - flight)) / flight;
      if (k <= 0 || k >= 1) continue;
      for (var j = 0; j < 6; j++) {
        final kk = k - j * 0.04;
        if (kk <= 0) continue;
        final p = Offset.lerp(vent, to, kk)! + l.lift((1.0 + 0.3 * d) * 4 * kk * (1 - kk) * 0.5);
        c.drawCircle(
          p,
          u * (j == 0 ? 0.06 : 0.035 * (1 - j / 6)),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = (j == 0 ? const Color(0xFFFFE6A0) : const Color(0xFFFF6A1A)).withValues(
              alpha: j == 0 ? 1 : 0.7 * (1 - j / 6),
            )
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * (j == 0 ? 0.02 : 0.015)),
        );
      }
    }
  }
}

/// What the Reckoning does to an Inn: a flash of fire and a column of smoke.
class RuinFx extends Fx {
  RuinFx(double start, this.vertex) : super(start, 2.0);
  final Vertex vertex;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final at = l.corner(vertex);
    final fire = math.max(0.0, 1 - t * 3);
    c.drawCircle(
      at + l.lift(0.1),
      u * 0.35,
      Paint()
        ..color = const Color(0xFFFF6A20).withValues(alpha: fire * 0.8)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.15),
    );
    for (var i = 0; i < 6; i++) {
      final k = (t - i * 0.08).clamp(0.0, 1.0);
      final p = at + l.lift(0.15 + k * 0.9) + Offset(u * 0.12 * math.sin(i * 1.7 + k * 3), 0);
      c.drawCircle(
        p,
        u * (0.06 + 0.14 * k),
        Paint()
          ..color = const Color(0xFF2B2622).withValues(alpha: (1 - k) * 0.6)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.06),
      );
    }
  }
}

/// The whole board lit or darkened for a moment.
class FlashFx extends Fx {
  FlashFx(double start, this.colour, this.strength, double duration) : super(start, duration);
  final Color colour;
  final double strength;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    c.drawRect(Offset.zero & size, Paint()..color = colour.withValues(alpha: strength * _bump(t, 0.08, 0.85)));
  }
}

/// Paints the running animations and, unless motion is reduced, the weather.
class FxPainter extends CustomPainter {
  FxPainter({required this.game, required this.l, required this.clock, required this.fx, required this.weather})
    : super(repaint: clock);

  final Game game;
  final BoardLayout l;
  final ValueNotifier<double> clock;
  final List<Fx> fx;
  final bool weather;

  @override
  void paint(Canvas canvas, Size size) {
    final now = clock.value;
    canvas.clipRect(Offset.zero & size);
    if (weather) {
      _firelight(canvas, now);
      _aftermath(canvas, now);
      _warnings(canvas, size, now);
      _fog(canvas, size, now);
    }
    for (final f in fx) {
      if (now < f.start || f.done(now)) continue;
      f.paint(canvas, l, size, ((now - f.start) / f.duration).clamp(0.0, 1.0));
    }
    if (weather) _lightning(canvas, size, now);
  }

  /// Life on the land a disaster left: smoke curling up from ash over smouldering cracks,
  /// light glinting and ripples spreading on floodwater.
  void _aftermath(Canvas c, double now) {
    final u = l.unit;
    for (final t in game.tiles.values) {
      final scar = IslesArt.scar(game, t);
      if (scar == null) continue;
      final centre = l.hex(t.hex);
      final seed = t.hex.q * 7 + t.hex.r * 13;
      if (scar == EventKind.volcano) {
        // the cracks breathe
        final heat = 0.6 + 0.4 * math.sin(now * 1.3 + seed);
        final glow = Rect.fromCenter(center: centre, width: u * 1.7, height: u * 1.7 * l.squash);
        c.drawOval(
          glow,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [
                const Color(0xFFFF5A14).withValues(alpha: 0.09 * heat),
                const Color(0x00FF5A14),
              ],
            ).createShader(glow),
        );
        // three wisps of smoke, each rising and thinning out over 7 seconds, then again
        for (var i = 0; i < 3; i++) {
          const period = 7.0;
          final k = ((now + i * period / 3 + seed * 0.37) % period) / period;
          final base = l.onHex(t.hex, _hash(seed + i) * 0.9 - 0.45, _hash(seed + i + 9) * 0.6 - 0.2);
          final drift = math.sin(now * 0.4 + i + seed) * u * 0.12 * k;
          final at = base + Offset(drift + u * 0.25 * k, -u * 0.9 * k);
          final r = u * (0.12 + 0.35 * k);
          final a = 0.32 * math.sin(math.pi * k);
          c.drawCircle(
            at,
            r,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  const Color(0xFF3A3532).withValues(alpha: a),
                  const Color(0x003A3532),
                ],
              ).createShader(Rect.fromCircle(center: at, radius: r)),
          );
        }
      } else {
        // glints: points of light that wink on the water
        for (var i = 0; i < 4; i++) {
          final k = ((now * 0.5 + i * 0.27 + seed * 0.13) % 1.0);
          final p = l.onHex(t.hex, _hash(seed * 3 + i) * 1.2 - 0.6, _hash(seed * 5 + i) * 1.0 - 0.5);
          final a = math.max(0.0, math.sin(math.pi * k * 3)) * (k < 1 / 3 ? 1 : 0) * 0.55;
          if (a <= 0) continue;
          c.drawCircle(
            p,
            u * 0.05,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = RadialGradient(
                colors: [
                  const Color(0xFFDDE6FF).withValues(alpha: a),
                  const Color(0x00DDE6FF),
                ],
              ).createShader(Rect.fromCircle(center: p, radius: u * 0.05)),
          );
        }
        // a slow ripple spreading from somewhere on the tile
        const period = 4.5;
        final k = ((now + seed * 0.29) % period) / period;
        final from = l.onHex(t.hex, _hash(seed + (now / period).floor()) * 0.8 - 0.4, 0.0);
        final r = u * (0.05 + 0.4 * k);
        c.drawOval(
          Rect.fromCenter(center: from, width: r * 2, height: r * 2 * l.squash),
          Paint()
            ..color = const Color(0xFFCFD8E0).withValues(alpha: 0.22 * (1 - k))
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.012,
        );
      }
    }
  }

  /// Warm light pooled round every building, flickering: in the dark, fire marks the living.
  void _firelight(Canvas c, double now) {
    final u = l.unit;
    for (final MapEntry(key: v, value: b) in game.buildings.entries) {
      final at = l.corner(v);
      final f = 0.75 + 0.25 * math.sin(now * 7.3 + v.hashCode % 17) * math.sin(now * 3.1 + v.hashCode % 5);
      final r = u * (b.guildhall ? 0.5 : 0.38);
      final rect = Rect.fromCenter(center: at, width: r * 2, height: r * 2 * l.squash);
      c.drawOval(
        rect,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFF9A3C).withValues(alpha: 0.16 * f),
              const Color(0x00FF9A3C),
            ],
          ).createShader(rect),
      );
    }
  }

  /// The tiles the coming disaster will hit, breathing in its colour.
  void _warnings(Canvas c, Size size, double now) {
    final next = game.next;
    if (next == null) return;
    final u = l.unit;
    switch (next.kind) {
      case EventKind.reckoning:
        // the sky turning faintly violet at its edges, and cloud beginning to circle the island
        final edge = Rect.fromCenter(center: l.center, width: size.longestSide * 1.3, height: size.longestSide * 1.3);
        c.drawRect(
          Offset.zero & size,
          Paint()
            ..shader = RadialGradient(
              colors: [
                const Color(0x00160828),
                const Color(0x00160828),
                const Color(0xFF160828).withValues(alpha: 0.4),
              ],
              stops: const [0, 0.45, 1],
            ).createShader(edge),
        );
        _cloudWheel(c, l, now, 1, 0.3);
        return;
      case EventKind.flood:
        // the sea running higher and rougher against the coast: a broken line of surf breathing
        final swell = 0.5 + 0.5 * math.sin(now * math.pi * 2 / 3.2);
        final r = u * (4.45 + 0.12 * swell);
        final surf = Rect.fromCenter(center: l.center, width: r * 2, height: r * 2 * l.squash);
        for (var i = 0; i < 24; i++) {
          final a = i / 24 * math.pi * 2 + math.sin(now * 0.3 + i) * 0.04;
          c.drawArc(
            surf,
            a,
            math.pi * 2 / 24 * (0.45 + 0.35 * _hash(i)),
            false,
            Paint()
              ..color = const Color(0xFFDCEBF2).withValues(alpha: (0.12 + 0.16 * swell) * (0.5 + 0.5 * _hash(i + 40)))
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.05
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03),
          );
        }
      case EventKind.volcano:
        // a wisp of smoke from the crater over faintly glowing cracks
        final crater = next.crater;
        if (crater != null) {
          final vent = l.hex(crater);
          final glow = Rect.fromCenter(center: vent, width: u * 0.9, height: u * 0.9 * l.squash);
          final flicker = 0.75 + 0.25 * math.sin(now * 2.3) * math.sin(now * 3.7);
          c.drawOval(
            glow,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = RadialGradient(
                colors: [
                  const Color(0xFFFF6A1A).withValues(alpha: 0.22 * flicker),
                  const Color(0x00FF6A1A),
                ],
              ).createShader(glow),
          );
          for (var i = 0; i < 5; i++) {
            final k = (now / 4.0 + i / 5) % 1.0;
            final at = vent + Offset(u * (0.12 * math.sin(now * 0.7 + i * 2) + 0.4 * k * k), -u * (0.2 + 1.3 * k));
            final rr = u * (0.12 + 0.35 * k);
            c.drawCircle(
              at,
              rr,
              Paint()
                ..shader = RadialGradient(
                  colors: [
                    Color.lerp(
                      const Color(0xFF6A3418),
                      const Color(0xFF555050),
                      k,
                    )!.withValues(alpha: 0.3 * math.sin(math.pi * k)),
                    const Color(0x00555050),
                  ],
                ).createShader(Rect.fromCircle(center: at, radius: rr)),
            );
          }
        }
    }
    final colour = Look.event(next.kind);
    final pulse = 0.5 + 0.5 * math.sin(now * math.pi * 2 / 1.8);
    for (final h in game.nextTiles) {
      // the glow seeping in from the edges breathes
      final shape = Path()..addPolygon(l.outline(h), true);
      c
        ..save()
        ..clipPath(shape)
        ..drawPath(
          shape,
          Paint()
            ..color = colour.withValues(alpha: 0.18 * pulse)
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = l.unit * 0.2
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, l.unit * 0.1),
        )
        ..restore();
    }
  }

  /// Banks of sea mist drifting slowly across.
  void _fog(Canvas c, Size size, double now) {
    final u = l.unit;
    for (var i = 0; i < 5; i++) {
      final speed = 0.012 + i * 0.004;
      final x = ((i * 0.31 + now * speed) % 1.4 - 0.2) * size.width;
      final y = size.height * (0.12 + i * 0.19);
      final r = u * (2.2 + i * 0.5);
      final rect = Rect.fromCenter(center: Offset(x, y), width: r * 2.4, height: r);
      c.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0xFF9FB0BC).withValues(alpha: 0.07), const Color(0x009FB0BC)],
          ).createShader(rect),
      );
    }
  }

  /// Now and then the sky flickers white: lightning far off.
  void _lightning(Canvas c, Size size, double now) {
    final t = now - lightningAt(now);
    if (t < 0 || t > 0.45) return;
    final strength = (t < 0.08 ? 1 - t / 0.08 : 0) * 0.16 + (t > 0.16 && t < 0.45 ? (1 - (t - 0.16) / 0.29) : 0) * 0.12;
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFDDE8FF).withValues(alpha: strength));
  }

  /// Seconds between lightning flashes, on average.
  static const lightningPeriod = 17.0;

  /// When the flash in the period that [now] falls in strikes (seconds on the board's clock).
  static double lightningAt(double now) {
    final cycle = (now / lightningPeriod).floor();
    return cycle * lightningPeriod + 4 + _hash(cycle + 3) * (lightningPeriod - 6);
  }

  static double _hash(int i) {
    final x = math.sin(i * 12.9898 + 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  bool shouldRepaint(FxPainter old) => old.l.unit != l.unit || old.weather != weather || old.game != game;
}
