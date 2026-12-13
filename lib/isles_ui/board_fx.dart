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
    : buildings = {for (final e in g.buildings.entries) e.key: (e.value.owner, e.value.stronghold)},
      tunnels = Map.of(g.tunnels),
      totem = g.totem,
      effects = {for (final t in g.tiles.values) t.hex: t.effect},
      turn = (g.round, g.current),
      rolled = g.rolled,
      next = g.next,
      last = g.lastEvent,
      offer = g.offer,
      over = g.phase == Phase.over;

  final Map<Vertex, (int, bool)> buildings;
  final Map<Edge, int> tunnels;
  final Hex? totem;
  final Map<Hex, TileEffect?> effects;
  final (int, int) turn;
  final bool rolled;
  final Announcement? next;
  final bool over;

  /// The trade on the table, to tell when a new offer or counter-offer is made.
  final Offer? offer;

  /// The last disaster to strike, to tell when a new one does (an Apocalypse changes no tile).
  final Announcement? last;

  bool _apocalypseIn(Game g) => !identical(g.lastEvent, last) && g.lastEvent?.kind == EventKind.apocalypse;

  /// The sounds for going from [this] to [g]'s state: each a name in assets/sounds and a delay
  /// in seconds, timed with the animations [changesTo] makes.
  List<(String, double)> soundsTo(Game g) {
    final cues = <(String, double)>[];
    final built = g.buildings.entries.any((e) {
      final before = buildings[e.key];
      return before == null || (e.value.stronghold && !before.$2);
    });
    if (built || g.tunnels.keys.any((e) => !tunnels.containsKey(e))) cues.add(('isles_build', 0));
    if (buildings.keys.any((v) => !g.buildings.containsKey(v))) cues.add(('isles_ruin', 0.3));
    if (g.totem != totem && g.totem != null && totem != null) cues.add(('isles_build', 0.2));
    final newRoll = g.rolled && (!rolled || turn != (g.round, g.current));
    if (g.dice case (final a, final b) when newRoll) {
      cues.add(('isles_dice', 0));
      if (a + b == 7) {
        cues.add(('isles_seven', 1.45));
      } else if (g.tiles.values.any(
        (t) =>
            t.number == a + b &&
            t.terrain.resource != null &&
            t.multiplier(g.round) > 0 &&
            t.hex.corners.any(g.buildings.containsKey),
      )) {
        cues.add(('isles_harvest', 1.2));
      }
    }
    final struck = {
      for (final t in g.tiles.values)
        if (t.effect case final e? when !identical(e, effects[t.hex])) e.cause,
    };
    if (struck.contains(EventKind.flood) || struck.contains(EventKind.apocalypse)) cues.add(('isles_flood', 0));
    if (struck.contains(EventKind.volcano) || struck.contains(EventKind.apocalypse)) cues.add(('isles_volcano', 0));
    if (g.offer != null && !identical(g.offer, offer)) cues.add(('offer', 0));
    if (g.offer == null && offer != null && g.log.isNotEmpty && g.log.last.contains('accepts')) cues.add(('deal', 0));
    if (_apocalypseIn(g)) {
      cues
        ..add(('isles_thunder', 0))
        ..add(('isles_volcano', 0.4));
    }
    if (g.next != null && next == null) cues.add(('isles_thunder', 0.2));
    if (g.phase == Phase.over && !over) cues.add(('win', 0.8));
    if (g.phase == Phase.play && turn.$2 != g.current && !newRoll) cues.add(('isles_turn', struck.isEmpty ? 0 : 1.2));
    return cues;
  }

  /// The animations for going from [this] to [g]'s state, starting at [now] seconds.
  List<Fx> changesTo(Game g, double now) {
    final fx = <Fx>[];
    for (final MapEntry(key: v, value: b) in g.buildings.entries) {
      final before = buildings[v];
      if (before == null || (b.stronghold && !before.$2)) {
        fx.add(BuildFx.corner(now, v, Look.player(b.owner), big: b.stronghold));
      }
    }
    for (final MapEntry(key: e, value: p) in g.tunnels.entries) {
      if (!tunnels.containsKey(e)) fx.add(BuildFx.side(now, e, Look.player(p)));
    }
    for (final v in buildings.keys) {
      if (!g.buildings.containsKey(v)) fx.add(RuinFx(now + 0.3, v));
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
                if ((b.stronghold ? 2 : 1) * m > 0) (v, b.owner, (b.stronghold ? 2 : 1) * m),
          ];
          fx.add(HarvestFx(now + 0.9 + i * 0.3, t.hex, r, gains, m));
          i++;
        }
      }
    }
    var strikes = 0;
    for (final t in g.tiles.values) {
      final e = t.effect;
      if (e != null && !identical(e, effects[t.hex])) {
        fx.add(StrikeFx(now + strikes * 0.07, t.hex, e.cause));
        strikes++;
      }
    }
    final erupted = g.lastEvent?.kind == EventKind.volcano ? g.lastEvent?.crater : null;
    if (strikes > 0 && erupted != null) {
      fx
        ..add(EruptionFx(now, erupted))
        ..add(FlashFx(now, const Color(0xFFFF8A3A), 0.25, 0.7));
    } else if (strikes > 0) {
      if (g.lastEvent?.kind == EventKind.flood) fx.add(SurgeFx(now));
      fx.add(FlashFx(now, const Color(0xFFD8E6FF), 0.22, 0.5));
    }
    if (_apocalypseIn(g)) {
      fx
        ..add(FlashFx(now, const Color(0xFF000000), 0.55, 3.0))
        ..add(ApocalypseFx(now, g.tiles.keys.toList()));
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

/// A new building or tunnel: a ring of its owner's colour and a puff of dust.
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

/// A disaster striking a tile: a surge of water, or a burst of fire and falling embers.
class StrikeFx extends Fx {
  StrikeFx(double start, this.hex, this.cause) : super(start, 2.4);
  final Hex hex;
  final EventKind cause;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final centre = l.hex(hex);
    final shape = Path()..addPolygon(l.outline(hex), true);
    final colour = Look.event(cause);
    final surge = _bump(t, 0.15, 0.7);
    c.drawPath(shape, Paint()..color = colour.withValues(alpha: surge * (cause == EventKind.volcano ? 0.14 : 0.16)));
    if (cause == EventKind.flood) {
      // the water climbs over the tile from its seaward side, a line of foam on its crest
      final rise = _easeOut((t / 0.55).clamp(0.0, 1.0));
      final ebb = t > 0.6 ? 1 - (t - 0.6) / 0.4 : 1.0;
      final box = shape.getBounds();
      final crest = box.bottom - box.height * rise;
      c
        ..save()
        ..clipPath(shape);
      final water = Rect.fromLTRB(box.left, crest, box.right, box.bottom);
      c.drawRect(
        water,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF7FD3F0).withValues(alpha: 0.55 * ebb),
              const Color(0xFF1C6C93).withValues(alpha: 0.35 * ebb),
            ],
          ).createShader(water),
      );
      final foam = Path()..moveTo(box.left, crest);
      for (var x = 0.0; x <= box.width; x += u * 0.08) {
        foam.lineTo(box.left + x, crest + math.sin(x / u * 9 + t * 14) * u * 0.035);
      }
      c
        ..drawPath(
          foam,
          Paint()
            ..color = const Color(0xFFF2FBFF).withValues(alpha: 0.85 * ebb)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.035
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.01),
        )
        ..restore();
      for (var i = 0; i < 3; i++) {
        final k = (t * 1.4 - i * 0.18).clamp(0.0, 1.0);
        if (k <= 0 || k >= 1) continue;
        final r = u * (0.2 + 0.85 * k);
        c.drawOval(
          Rect.fromCenter(center: centre, width: r * 2, height: r * 2 * l.squash),
          Paint()
            ..color = const Color(0xFFD5F4FF).withValues(alpha: (1 - k) * 0.32)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.03,
        );
      }
    } else {
      // the ground glows from below, brightest in the middle, then cools
      final heat = _bump(t, 0.2, 0.6);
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
                const Color(0xFFFF8A2A).withValues(alpha: 0.55 * heat),
                const Color(0xFFB0200A).withValues(alpha: 0.25 * heat),
                const Color(0x00B0200A),
              ],
            ).createShader(glow),
        )
        ..restore();
      final rnd = math.Random(hex.hashCode);
      for (var i = 0; i < 18; i++) {
        final ox = (rnd.nextDouble() - 0.5) * 1.4, oy = (rnd.nextDouble() - 0.5) * 1.2;
        final speed = 0.5 + rnd.nextDouble();
        final p = l.onHex(hex, ox, oy) + l.lift(0.1 + t * speed * 0.9);
        c.drawCircle(
          p,
          u * 0.018 * (1 + rnd.nextDouble()),
          Paint()
            ..color = Color.lerp(const Color(0xFFFFE08A), const Color(0xFFFF4A10), t)!.withValues(alpha: (1 - t) * 0.95)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.012),
        );
      }
    }
  }
}

/// A Flood: the sea rises on every side at once, a ring of foam closing in on the island and
/// breaking over its coast.
class SurgeFx extends Fx {
  SurgeFx(double start) : super(start, 2.2);

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    for (var i = 0; i < 3; i++) {
      final k = ((t - i * 0.12) / 0.8).clamp(0.0, 1.0);
      if (k <= 0) continue;
      final r = u * (7.0 - 3.4 * _easeOut(k));
      final fade = (1 - k) * (i == 0 ? 1.0 : 0.6);
      final oval = Rect.fromCenter(center: l.center, width: r * 2, height: r * 2 * l.squash);
      c
        ..drawOval(
          oval,
          Paint()
            ..color = const Color(0xFFBFD6E0).withValues(alpha: 0.5 * fade)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.4
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.18),
        )
        ..drawOval(
          oval,
          Paint()
            ..color = const Color(0xFFEAF4F8).withValues(alpha: 0.25 * fade)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.03,
        );
    }
  }
}

/// The Apocalypse: a blood-red shockwave rolling out from the island's heart, the ground lit
/// from below along every tile's seams, and the sky flaring.
class ApocalypseFx extends Fx {
  ApocalypseFx(double start, this.tiles) : super(start, 3.0);
  final List<Hex> tiles;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    // a red sky-flare
    c.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF8A0E0A).withValues(alpha: 0.22 * _bump(t, 0.05, 0.8)),
    );
    // the seams between the tiles burn
    final seam = _bump(t, 0.15, 0.6);
    for (final h in tiles) {
      c.drawPath(
        Path()..addPolygon(l.outline(h), true),
        Paint()
          ..color = const Color(0xFFFF3A14).withValues(alpha: 0.55 * seam)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03),
      );
    }
    // two shockwaves
    for (var i = 0; i < 2; i++) {
      final k = ((t - i * 0.25) / 0.7).clamp(0.0, 1.0);
      if (k <= 0 || k >= 1) continue;
      final r = u * (0.3 + 6.5 * _easeOut(k));
      c.drawOval(
        Rect.fromCenter(center: l.center, width: r * 2, height: r * 2 * l.squash),
        Paint()
          ..color = const Color(0xFFFF4A1A).withValues(alpha: 0.7 * (1 - k))
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.12 * (1 - k)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.05),
      );
    }
  }
}

/// The crater blowing: a shockwave, a fountain of lava arcing out and falling back, and a
/// column of smoke climbing and spreading.
class EruptionFx extends Fx {
  EruptionFx(double start, this.crater) : super(start, 3.4);
  final Hex crater;

  @override
  void paint(Canvas c, BoardLayout l, Size size, double t) {
    final u = l.unit;
    final vent = l.hex(crater);
    // the same throws every frame: every random value is drawn, in order, before any is skipped
    final smoke = math.Random(crater.hashCode);
    final bombs = math.Random(crater.hashCode + 1);
    // the shockwave across the ground
    final w = (t * 4).clamp(0.0, 1.0);
    if (w < 1) {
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
    // smoke: big soft puffs climbing out of the vent
    for (var i = 0; i < 10; i++) {
      final spread = smoke.nextDouble() - 0.5;
      final born = i * 0.05;
      final k = ((t - born) / (1 - born)).clamp(0.0, 1.0);
      if (k <= 0) continue;
      final side = spread * u * 0.9 * k;
      final at = vent + Offset(side + u * 0.3 * k * k, -u * (0.3 + 2.4 * _easeOut(k)));
      final r = u * (0.2 + 0.7 * k);
      final a = 0.55 * math.sin(math.pi * math.min(1.0, k * 1.2)) * (1 - k * 0.4);
      c.drawCircle(
        at,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF6A564A).withValues(alpha: a),
              const Color(0x006A564A),
            ],
          ).createShader(Rect.fromCircle(center: at, radius: r)),
      );
    }
    // the vent's glare
    final g = _bump(t, 0.05, 0.6);
    final glare = Rect.fromCenter(center: vent, width: u * 1.4, height: u * 1.4 * l.squash);
    c.drawOval(
      glare,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF7A1A).withValues(alpha: 0.6 * g),
            const Color(0x00FF7A1A),
          ],
        ).createShader(glare),
    );
    // lava bombs: thrown up and out, falling back on the tiles around
    for (var i = 0; i < 36; i++) {
      final launch = bombs.nextDouble() * 0.35;
      final flight = 0.45 + bombs.nextDouble() * 0.35;
      final dir = bombs.nextDouble() * math.pi * 2;
      final reach = u * (0.3 + bombs.nextDouble() * 1.3);
      final height = 0.6 + bombs.nextDouble() * 1.1;
      final size = 0.03 + 0.03 * bombs.nextDouble();
      final k = (t - launch) / flight;
      if (k <= 0 || k >= 1) continue;
      final ground = vent + Offset(math.cos(dir) * reach * k, math.sin(dir) * reach * k * l.squash);
      final p = ground + l.lift(height * 4 * k * (1 - k));
      final hot = Color.lerp(const Color(0xFFFFF0B0), const Color(0xFFD8300A), k)!;
      c.drawCircle(
        p,
        u * size * 3,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [hot.withValues(alpha: 0.35), hot.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: p, radius: u * size * 3)),
      );
      c.drawCircle(
        p,
        u * size,
        Paint()
          ..color = hot.withValues(alpha: 0.95)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.012),
      );
    }
  }
}

/// What an Apocalypse does to a Bunker: a flash of fire and a column of smoke.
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
      _volcano(canvas, now);
      _firelight(canvas, now);
      _aftermath(canvas, now);
      _warnings(canvas, now);
      _fog(canvas, size, now);
    }
    for (final f in fx) {
      if (now < f.start || f.done(now)) continue;
      f.paint(canvas, l, size, ((now - f.start) / f.duration).clamp(0.0, 1.0));
    }
    if (weather) _lightning(canvas, size, now);
  }

  /// Where the volcano's crater is on the rendered sea, in board units from the island's
  /// centre (printed by tools/art/seascape.py).
  static const crater = Offset(-6.3, -1.95);

  /// The volcano on its island to the west: the crater breathes fire, ash rolls up from it
  /// and drifts away west, and now and then it throws up sparks.
  void _volcano(Canvas c, double now) {
    final u = l.unit;
    final at = l.center + crater * u;
    final breath = 0.65 + 0.2 * math.sin(now * 1.7) + 0.15 * math.sin(now * 4.1);
    final glow = Rect.fromCircle(center: at, radius: u * 0.45);
    c.drawOval(
      glow,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF7A2A).withValues(alpha: 0.5 * breath),
            const Color(0x00FF4A10),
          ],
        ).createShader(glow),
    );
    // ash: puffs rolling out of the crater, swelling and blown away west, thinning out
    const puffs = 9, period = 12.0;
    for (var i = 0; i < puffs; i++) {
      final k = ((now + i * period / puffs) % period) / period;
      final sway = math.sin(now * 0.3 + i * 1.7) * u * 0.08;
      final p = at + Offset(-u * 1.8 * k + sway, -u * 0.55 * k + u * 0.35 * k * k);
      final r = u * (0.16 + 0.7 * k);
      final a = 0.75 * math.sin(math.pi * math.min(1.0, k * 1.25)) * (1 - k * 0.5);
      if (a <= 0.01) continue;
      // lit orange from below near the crater, then cold grey
      final w = math.min(1.0, k * 3);
      int mix(int a, int b) => (a + (b - a) * w).round();
      // soft edged from rings of plain fill (cheap, and the same on every renderer)
      for (final (scale, share) in const [(1.0, 0.25), (0.78, 0.3), (0.55, 0.45)]) {
        c.drawCircle(
          p,
          r * scale,
          Paint()..color = Color.fromRGBO(mix(0x9A, 0x9C), mix(0x6A, 0x96), mix(0x48, 0x90), a * share),
        );
      }
    }
    // a burst of sparks every few seconds, thrown up and falling back
    const burst = 7.0;
    final v = (now % burst) / burst;
    final round = (now / burst).floor();
    for (var i = 0; i < 12; i++) {
      final launch = _hash(round * 31 + i) * 0.1;
      final s = (v - launch) / 0.18;
      if (s <= 0 || s >= 1) continue;
      final dir = (_hash(round * 17 + i + 60) - 0.5) * 1.6;
      final up = u * (0.35 + 0.45 * _hash(round * 13 + i + 80));
      final p = at + Offset(dir * u * 0.45 * s, -up * 4 * s * (1 - s));
      c.drawCircle(
        p,
        math.max(1.0, u * 0.022),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = Color.lerp(const Color(0xFFFFE6A0), const Color(0xFFE0401A), s)!.withValues(alpha: 1 - s * 0.6),
      );
    }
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
      final r = u * (b.stronghold ? 0.5 : 0.38);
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
  void _warnings(Canvas c, double now) {
    final next = game.next;
    if (next == null || next.kind == EventKind.apocalypse) return;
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
