/// The island, drawn from the rules engine's state, and taps on it.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../isles/isles.dart';
import 'sounds.dart';
import 'art.dart';
import 'board_fx.dart';
import 'look.dart';

const _sqrt3 = 1.7320508075688772;

/// Where hexes, corners and sides sit on screen.
///
/// Flat, the island is seen from straight above. [angled], it is seen from the rendered
/// art's camera: looking north and down at 33 degrees, so the board's depth is squashed and
/// heights rise up the screen. Every point given here is on the ground.
class BoardLayout {
  BoardLayout(Size size, {this.angled = false})
    : unit = angled
          ? math.min(size.width / 10.4, size.height / 5.9)
          : math.min(size.width / (5 * _sqrt3 + 1.6), size.height / 9.6),
      center = size.center(Offset.zero) {
    if (angled) center = center.translate(0, -unit * 0.1);
  }

  /// The island fitted into the part of [size] left inside [inset]: the board fills a whole
  /// screen of sea, while the island keeps clear of the controls laid over it.
  factory BoardLayout.within(Size size, EdgeInsets inset, {bool angled = false}) =>
      BoardLayout(inset.deflateSize(size), angled: angled)..center += Offset(inset.left, inset.top);

  final bool angled;

  /// The distance from a hex's centre to its corners.
  final double unit;
  Offset center;

  /// How much the board's depth (north to south) is squashed on screen.
  double get squash => angled ? IslesArt.squash : 1;

  /// A point on the ground [x], [y] world units from the centre (y grows southward).
  Offset ground(double x, double y) => center + Offset(unit * x, unit * y * squash);

  /// How far up the screen something [z] world units tall reaches.
  Offset lift(double z) => Offset(0, angled ? -unit * z * IslesArt.rise : 0);

  Offset hex(Hex h) => ground(_sqrt3 * (h.q + h.r / 2), 1.5 * h.r);
  Offset corner(Vertex v) => (hex(v.a) + hex(v.b) + hex(v.c)) / 3;
  Offset side(Edge e) => (hex(e.a) + hex(e.b)) / 2;
  List<Offset> outline(Hex h) => [for (final v in h.corners) corner(v)];

  /// A point on [h]'s ground, offset from its centre in world units (y southward).
  Offset onHex(Hex h, double dx, double dy) => hex(h) + Offset(unit * dx, unit * dy * squash);
}

/// What can be tapped right now, and the label to show on each tappable tile.
class BoardTargets {
  const BoardTargets({this.corners = const {}, this.sides = const {}, this.tiles = const {}});
  static const none = BoardTargets();

  /// Tile label for a totem spot where a rival can be robbed: drawn as a small hand, not as text.
  static const steal = '\u{1F91A}';

  final Set<Vertex> corners;
  final Set<Edge> sides;
  final Map<Hex, String> tiles;

  // Equal by content: the table makes new targets on every rebuild, and the board must not
  // repaint (a whole-island redraw) unless they really changed.
  @override
  bool operator ==(Object other) =>
      other is BoardTargets &&
      setEquals(other.corners, corners) &&
      setEquals(other.sides, sides) &&
      mapEquals(other.tiles, tiles);

  @override
  int get hashCode => Object.hash(corners.length, sides.length, tiles.length);
}

class IslesBoard extends StatefulWidget {
  const IslesBoard({
    super.key,
    required this.game,
    required this.version,
    this.targets = BoardTargets.none,
    this.onCorner,
    this.onSide,
    this.onTile,
    this.preview = false,
    this.floating = false,
    this.inset = EdgeInsets.zero,
  });

  final Game game;

  /// A still picture of the island, as on the landing page: its weather moves, but it makes
  /// no sound (no ambience, thunder or game sounds).
  final bool preview;

  /// The island floats over a backdrop: the sea fades out at the edges to show what is behind.
  final bool floating;

  /// The part of the board's box that the island keeps clear of (the sea still fills it).
  final EdgeInsets inset;

  /// Changes whenever [game] does, so the board repaints.
  final int version;
  final BoardTargets targets;
  final ValueChanged<Vertex>? onCorner;
  final ValueChanged<Edge>? onSide;
  final ValueChanged<Hex>? onTile;

  @override
  State<IslesBoard> createState() => _IslesBoardState();
}

class _IslesBoardState extends State<IslesBoard> with SingleTickerProviderStateMixin {
  final _art = IslesArt.instance;

  /// Seconds since the board appeared: drives the animations over it.
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((elapsed) {
    final before = _clock.value;
    _clock.value = elapsed.inMicroseconds / 1e6;
    _fx.removeWhere((f) => f.done(_clock.value));
    // thunder rolls in a moment after each flash of lightning
    final bolt = FxPainter.lightningAt(_clock.value);
    if (!_calm && !widget.preview && before < bolt && _clock.value >= bolt) {
      SoundFx.later('isles_thunder', 1.3, volume: 0.3);
    }
  });
  bool _calm = false;
  final List<Fx> _fx = [];

  /// A struck tile the pointer is over (or that was tapped): its card shows what the disaster
  /// does to it, round by round.
  Hex? _peek;

  Hex? _struckNear(BoardLayout l, Offset at) {
    final g = widget.game;
    Hex? best;
    var bestD = l.unit * 0.85;
    for (final t in g.tiles.values) {
      if (t.activeEffect(g.round) == null || t.terrain.resource == null) continue;
      final d = (l.hex(t.hex) - at).distance;
      if (d < bestD) {
        bestD = d;
        best = t.hex;
      }
    }
    return best;
  }

  /// The state last shown, taken when it is shown (the game is changed in place).
  late BoardSnapshot _seen;

  @override
  void initState() {
    super.initState();
    _seen = BoardSnapshot.of(widget.game);
    if (!widget.preview) {
      SoundFx.loop('isles_ambience', volume: 0.3);
      SoundFx.startMusic();
    }
    _art.addListener(_artChanged);
    _artChanged();
  }

  /// The animations run only over the rendered board (never in tests, which do not load it).
  void _artChanged() {
    if (_art.ready && !_ticker.isActive) _ticker.start();
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(IslesBoard old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version || !identical(old.game, widget.game)) {
      if (identical(old.game, widget.game)) {
        if (_art.ready) _fx.addAll(_seen.changesTo(widget.game, _clock.value));
        if (!widget.preview) {
          for (final (name, delay) in _seen.soundsTo(widget.game)) {
            SoundFx.later(name, delay);
          }
        }
      }
      _seen = BoardSnapshot.of(widget.game);
    }
  }

  @override
  void dispose() {
    _art.removeListener(_artChanged);
    if (!widget.preview) {
      SoundFx.stopLoop();
      SoundFx.stopMusic();
    }
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _art.ready;
    final calm = _calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final layout = BoardLayout.within(size, widget.inset, angled: ready);
        final g = widget.game;
        final peek = _peek;
        final peekTile = peek == null ? null : g.tiles[peek];
        return MouseRegion(
          onHover: widget.preview
              ? null
              : (e) {
                  final h = _struckNear(layout, e.localPosition);
                  if (h != _peek) setState(() => _peek = h);
                },
          onExit: (_) {
            if (_peek != null) setState(() => _peek = null);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tap(layout, d.localPosition),
            child: Stack(
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: ready
                        ? _ArtBoardPainter(
                            g,
                            widget.version,
                            widget.targets,
                            layout,
                            _art,
                            floating: widget.preview || widget.floating,
                            inScene: widget.floating && !widget.preview,
                          )
                        : _BoardPainter(g, widget.version, widget.targets, layout),
                  ),
                ),
                if (ready)
                  IgnorePointer(
                    child: CustomPaint(
                      size: size,
                      painter: FxPainter(game: g, l: layout, clock: _clock, fx: _fx, weather: !calm && !widget.preview),
                    ),
                  ),
                if (peekTile != null && peekTile.activeEffect(g.round) != null) _peekCard(layout, size, peekTile),
              ],
            ),
          ),
        );
      },
    );
  }

  void _tap(BoardLayout l, Offset at) {
    T? nearest<T>(Iterable<T> items, Offset Function(T) pos, double reach) {
      T? best;
      var bestD = reach;
      for (final i in items) {
        final d = (pos(i) - at).distance;
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
      return best;
    }

    final targets = widget.targets;
    // a building stands up from its corner (a Stronghold's tower most of all): a tap on its
    // body counts as a tap on its corner
    Offset cornerAt(Vertex v) => switch (widget.game.buildings[v]) {
      null => l.corner(v),
      final b => l.corner(v) + l.lift(b.stronghold ? 0.3 : 0.18),
    };
    if (nearest(targets.corners, cornerAt, l.unit * 0.55) case final v?) return widget.onCorner?.call(v);
    if (nearest(targets.sides, l.side, l.unit * 0.45) case final e?) return widget.onSide?.call(e);
    if (nearest(targets.tiles.keys, l.hex, l.unit * 0.9) case final h?) return widget.onTile?.call(h);
    // a tap anywhere else: show (or hide) a struck tile's card
    final h = _struckNear(l, at);
    setState(() => _peek = h == _peek ? null : h);
  }

  /// What a disaster does to [t]: this round's yield in big type, then every round it lasts.
  Widget _peekCard(BoardLayout l, Size size, Tile t) {
    final g = widget.game;
    final e = t.activeEffect(g.round)!;
    final r = t.terrain.resource!;
    final m = t.multiplier(g.round);
    final end = e.start + e.pattern.boxes.length;
    const w = 230.0;
    final at = l.hex(t.hex);
    final left = (at.dx - w / 2).clamp(4.0, math.max(4.0, size.width - w - 4)).toDouble();
    final above = at.dy - l.unit * 0.9 > 150;
    String says(int x) => switch (x) {
      0 => 'nothing',
      2 => 'double',
      _ => 'normal',
    };
    Color hue(int x) => switch (x) {
      0 => const Color(0xFFFF7A6A),
      2 => const Color(0xFF8CE08A),
      _ => Colors.white70,
    };
    return Positioned(
      left: left,
      top: above ? null : at.dy + l.unit * 0.7,
      bottom: above ? size.height - at.dy + l.unit * 0.7 : null,
      width: w,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: const Color(0xF0120E0A),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Look.event(e.cause)),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
          ),
          child: DefaultTextStyle(
            style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${e.cause.label}: ${t.terrain.label}${t.number == null ? '' : ' · ${t.number}'}',
                  style: TextStyle(fontFamily: 'Cinzel', fontWeight: FontWeight.w700, color: Look.event(e.cause)),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'This round: '),
                      TextSpan(
                        text: m == 1 ? 'normal ${r.label}' : '×$m ${r.label} (${says(m)})',
                        style: TextStyle(color: hue(m), fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                for (var round = g.round + 1; round < end; round++)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: 'Round $round: '),
                        TextSpan(
                          text: '×${t.multiplier(round)} ${says(t.multiplier(round))}',
                          style: TextStyle(color: hue(t.multiplier(round)), fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Text('Back to normal from round $end.', style: const TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.g, this.version, this.targets, this.l);

  final Game g;
  final int version;
  final BoardTargets targets;
  final BoardLayout l;

  double get u => l.unit;

  @override
  void paint(Canvas canvas, Size size) {
    _sea(canvas);
    for (final h in g.harbours) {
      _harbour(canvas, h);
    }
    for (final t in g.tiles.values) {
      _tile(canvas, t);
    }
    _warning(canvas);
    _totem(canvas);
    for (final MapEntry(key: e, value: p) in g.tunnels.entries) {
      _tunnel(canvas, e, Look.player(p));
    }
    for (final MapEntry(key: v, value: b) in g.buildings.entries) {
      _building(canvas, l.corner(v), b);
      if (b.warded) _ward(canvas, l.corner(v));
    }
    _targets(canvas);
  }

  Path _path(List<Offset> pts) => Path()..addPolygon(pts, true);

  void _sea(Canvas c) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.04);
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..style = PaintingStyle.stroke;
    for (final h in Hex.disc(Rules.islandRadius + 1)) {
      if (g.tiles.containsKey(h)) continue;
      final p = _path(l.outline(h));
      c
        ..drawPath(p, paint)
        ..drawPath(p, line);
    }
  }

  void _tile(Canvas c, Tile t) {
    final centre = l.hex(t.hex);
    final shape = _path(l.outline(t.hex));
    final base = Look.terrain(t.terrain);
    c.drawPath(
      shape,
      Paint()
        ..shader = RadialGradient(
          colors: [Color.lerp(base, Colors.white, 0.18)!, base],
        ).createShader(Rect.fromCircle(center: centre, radius: u)),
    );
    c.drawPath(
      shape,
      Paint()
        ..color = const Color(0xFF0D2230)
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.06,
    );
    _icon(c, Look.terrainIcon(t.terrain), centre - Offset(0, u * 0.5), u * 0.36, Colors.white.withValues(alpha: 0.75));

    if (t.number case final n?) {
      // an iron plaque rimmed in bronze, as on the rendered board, the odds notched under the number
      final at = centre + Offset(0, u * 0.08);
      final plate = RRect.fromRectAndRadius(
        Rect.fromCenter(center: at, width: u * 0.58, height: u * 0.52),
        Radius.circular(u * 0.09),
      );
      c
        ..drawRRect(plate, Paint()..color = const Color(0xFF221D18))
        ..drawRRect(
          plate,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.03
            ..color = Look.bronze.withValues(alpha: 0.85),
        );
      final hot = n == 6 || n == 8;
      final ink = hot ? Look.ember : Look.parchment;
      _text(c, '$n', at - Offset(0, u * 0.05), u * 0.27, ink);
      final notches = Rules.pips(n);
      final notch = Paint()
        ..color = ink.withValues(alpha: 0.85)
        ..strokeWidth = u * 0.022
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < notches; i++) {
        final x = at.dx + (i - (notches - 1) / 2) * u * 0.06;
        c.drawLine(Offset(x, at.dy + u * 0.13), Offset(x, at.dy + u * 0.19), notch);
      }
    }

    // A disaster's pattern: dimmed while it makes nothing, gilded while it makes double.
    final effect = t.activeEffect(g.round);
    if (effect != null && t.terrain.resource != null) {
      final m = t.multiplier(g.round);
      if (m == 0) {
        c.drawPath(shape, Paint()..color = Colors.black.withValues(alpha: 0.55));
        _badge(c, centre + Offset(0, u * 0.08), '×0', Colors.white, Colors.black87);
      } else if (m == 2) {
        c.drawPath(
          shape,
          Paint()
            ..color = const Color(0xFFFFD740)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.09,
        );
        _badge(c, centre + Offset(u * 0.42, -u * 0.18), '×2', Colors.black, const Color(0xFFFFD740));
      }
      _strip(c, centre + Offset(0, u * 0.6), effect);
    }
  }

  /// The disaster pattern's 5 boxes, the current round's one outlined.
  void _strip(Canvas c, Offset at, TileEffect e) {
    final w = u * 0.13, gap = u * 0.03;
    final boxes = e.pattern.boxes;
    final start = at.dx - (boxes.length * w + (boxes.length - 1) * gap) / 2;
    final now = g.round - e.start;
    _icon(c, Look.eventIcon(e.cause), Offset(start - w * 0.8, at.dy), w * 1.2, Look.event(e.cause));
    for (var i = 0; i < boxes.length; i++) {
      final r = Rect.fromLTWH(start + i * (w + gap), at.dy - w / 2, w, w);
      final colour = switch (boxes[i]) {
        0 => const Color(0xFF4E1A1A),
        2 => const Color(0xFFFFD740),
        _ => Colors.white70,
      };
      c.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(w * 0.2)),
        Paint()..color = colour.withValues(alpha: i < now ? 0.35 : 1),
      );
      if (i == now) {
        c.drawRRect(
          RRect.fromRectAndRadius(r.inflate(w * 0.12), Radius.circular(w * 0.25)),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.18,
        );
      }
    }
  }

  /// The tiles the announced event will hit next round.
  void _warning(Canvas c) {
    final next = g.next;
    if (next == null || next.kind == EventKind.apocalypse) return;
    final colour = Look.event(next.kind);
    for (final h in g.nextTiles) {
      final centre = l.hex(h);
      final inner = [for (final p in l.outline(h)) centre + (p - centre) * 0.86];
      c.drawPath(
        _path(inner),
        Paint()
          ..color = colour
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.07,
      );
      c.drawPath(_path(inner), Paint()..color = colour.withValues(alpha: 0.14));
    }
    if (next.crater case final crater?) {
      final at = l.hex(crater) + Offset(u * 0.45, -u * 0.42);
      c.drawCircle(at, u * 0.2, Paint()..color = Colors.black87);
      _icon(c, Icons.volcano, at, u * 0.3, colour);
    }
  }

  /// The totem: a tall marker on the tile the next Flood or Volcano also hits.
  void _totem(Canvas c) {
    final h = g.totem;
    if (h == null) return;
    final at = l.hex(h) + Offset(-u * 0.48, -u * 0.36);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: at, width: u * 0.26, height: u * 0.5),
      Radius.circular(u * 0.07),
    );
    c
      ..drawRRect(body.inflate(u * 0.03), Paint()..color = Colors.black87)
      ..drawRRect(body, Paint()..color = const Color(0xFF8D6E63))
      ..drawRRect(
        body,
        Paint()
          ..color = const Color(0xFFFFE082)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.035,
      );
    for (final dy in [-0.13, 0.05]) {
      final eye = at + Offset(0, u * dy);
      c
        ..drawCircle(eye + Offset(-u * 0.055, 0), u * 0.03, Paint()..color = const Color(0xFFFFE082))
        ..drawCircle(eye + Offset(u * 0.055, 0), u * 0.03, Paint()..color = const Color(0xFFFFE082));
    }
  }

  void _harbour(Canvas c, Harbour h) {
    final land = h.land(g.tiles);
    final sea = h.side.a == land ? h.side.b : h.side.a;
    final mid = l.side(h.side);
    final at = mid + (l.hex(sea) - mid) * 0.5;
    final pier = Paint()
      ..color = const Color(0xFFBCAAA4)
      ..strokeWidth = u * 0.06
      ..strokeCap = StrokeCap.round;
    for (final v in h.side.ends) {
      c.drawLine(l.corner(v) + (at - l.corner(v)) * 0.25, at, pier);
    }
    c.drawCircle(at, u * 0.25, Paint()..color = const Color(0xFFF5ECD7));
    c.drawCircle(
      at,
      u * 0.25,
      Paint()
        ..color = const Color(0xFF5D4037)
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.04,
    );
    if (h.resource case final r?) {
      _icon(
        c,
        Look.resourceIcon(r),
        at - Offset(0, u * 0.07),
        u * 0.22,
        Color.lerp(Look.resource(r), Colors.black, 0.35)!,
      );
      _text(c, '2:1', at + Offset(0, u * 0.12), u * 0.12, const Color(0xFF3E2723));
    } else {
      _text(c, '3:1', at, u * 0.17, const Color(0xFF3E2723));
    }
  }

  void _tunnel(Canvas c, Edge e, Color colour) {
    final ends = e.ends;
    final a = l.corner(ends[0]), b = l.corner(ends[1]);
    final from = a + (b - a) * 0.14, to = b + (a - b) * 0.14;
    c
      ..drawLine(
        from,
        to,
        Paint()
          ..color = Colors.black87
          ..strokeWidth = u * 0.2
          ..strokeCap = StrokeCap.round,
      )
      ..drawLine(
        from,
        to,
        Paint()
          ..color = colour
          ..strokeWidth = u * 0.12
          ..strokeCap = StrokeCap.round,
      );
  }

  /// A Storm Ward's pale shield over a guarded building.
  void _ward(Canvas c, Offset at) {
    final glow = Paint()
      ..color = const Color(0xFF9FD8FF).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.04
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03);
    c.drawOval(Rect.fromCenter(center: at, width: u * 0.7, height: u * 0.7 * l.squash), glow);
    final tag = at + l.lift(0.55) + Offset(u * 0.22, 0);
    c
      ..drawCircle(tag, u * 0.13, Paint()..color = const Color(0xE6101820))
      ..drawCircle(
        tag,
        u * 0.13,
        Paint()
          ..color = const Color(0xFF9FD8FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.025,
      );
    _icon(c, Icons.shield, tag, u * 0.17, const Color(0xFF9FD8FF));
  }

  void _building(Canvas c, Offset at, Building b) {
    final colour = Look.player(b.owner);
    final border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.05;
    if (b.stronghold) {
      c
        ..drawCircle(at, u * 0.27, Paint()..color = Colors.black54)
        ..drawCircle(at, u * 0.24, Paint()..color = colour)
        ..drawCircle(at, u * 0.24, border);
      _icon(c, Icons.castle, at, u * 0.3, Colors.white);
      if (b.home) {
        final tag = at + Offset(u * 0.2, -u * 0.2);
        c
          ..drawCircle(tag, u * 0.11, Paint()..color = Colors.white)
          ..drawCircle(tag, u * 0.08, Paint()..color = colour);
        _text(c, 'H', tag, u * 0.11, Colors.white);
      }
    } else {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: at, width: u * 0.34, height: u * 0.34),
        Radius.circular(u * 0.06),
      );
      c
        ..drawRRect(r.inflate(u * 0.03), Paint()..color = Colors.black54)
        ..drawRRect(r, Paint()..color = colour)
        ..drawRRect(r, border);
      if (b.home) _text(c, 'H', at, u * 0.2, Colors.white);
    }
  }

  void _targets(Canvas c) {
    final ring = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.04;
    for (final v in targets.corners) {
      final at = l.corner(v);
      c
        ..drawCircle(at, u * 0.16, Paint()..color = Colors.white.withValues(alpha: 0.45))
        ..drawCircle(at, u * 0.16, ring);
    }
    for (final e in targets.sides) {
      final ends = e.ends;
      final a = l.corner(ends[0]), b = l.corner(ends[1]);
      c.drawLine(
        a + (b - a) * 0.2,
        b + (a - b) * 0.2,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.7)
          ..strokeWidth = u * 0.1
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final MapEntry(key: h, value: label) in targets.tiles.entries) {
      final centre = l.hex(h);
      final inner = [for (final p in l.outline(h)) centre + (p - centre) * 0.92];
      c.drawPath(
        _path(inner),
        Paint()
          ..color = Colors.white.withValues(alpha: label.isEmpty ? 0.35 : 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * (label.isEmpty ? 0.025 : 0.06),
      );
      _tileMark(c, centre - Offset(0, u * 0.2), label, Colors.white);
    }
  }

  void _tileMark(Canvas c, Offset at, String label, Color fill) {
    if (label == BoardTargets.steal) {
      final r = u * 0.13;
      c
        ..drawCircle(at + Offset(0, r * 0.15), r * 1.1, Paint()..color = Colors.black54)
        ..drawCircle(at, r, Paint()..color = fill);
      _icon(c, Icons.back_hand, at, r * 1.25, const Color(0xFF5A1D10));
    } else {
      _badge(c, at, label, Colors.black, fill);
    }
  }

  void _badge(Canvas c, Offset at, String text, Color ink, Color fill) {
    final tp = _painter(text, u * 0.2, ink);
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: at, width: tp.width + u * 0.16, height: tp.height + u * 0.08),
      Radius.circular(u * 0.1),
    );
    c.drawRRect(r, Paint()..color = fill);
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  TextPainter _painter(
    String text,
    double size,
    Color colour, {
    String? family,
    String? package,
    FontWeight weight = FontWeight.w700,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: size,
        color: colour,
        fontWeight: weight,
        fontFamily: family ?? 'Roboto',
        package: package,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  void _text(Canvas c, String text, Offset at, double size, Color colour) {
    final tp = _painter(text, size, colour);
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _icon(Canvas c, IconData icon, Offset at, double size, Color colour) {
    final tp = _painter(
      String.fromCharCode(icon.codePoint),
      size,
      colour,
      family: icon.fontFamily,
      package: icon.fontPackage,
      weight: FontWeight.normal,
    );
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_BoardPainter old) => old.version != version || old.targets != targets || old.l.unit != l.unit;
}

/// The island in its rendered art, seen from the art's camera: the sea, the tiles in their
/// current state, then everything standing on them, painted from the back (north) forwards.
class _ArtBoardPainter extends _BoardPainter {
  _ArtBoardPainter(
    super.g,
    super.version,
    super.targets,
    super.l,
    this.art, {
    this.floating = false,
    this.inScene = false,
  });

  final IslesArt art;

  /// A preview floating on a page: the sea melts away to nothing at its edges instead of
  /// filling a dark box.
  final bool floating;

  /// The island stands in its own water over a scene behind the board (the table's dusk):
  /// the sea melts away round the island rather than at the box's edges, and the tiles show
  /// only their faces, the rendered coast forming their sides.
  final bool inScene;

  static final _smooth = Paint()
    ..filterQuality = FilterQuality.medium
    ..isAntiAlias = true;

  /// Where a tile's number plaque lies: south of its middle, clear of the tile's landmark.
  static const _plaqueAt = 0.3;

  /// The rendered art is lit for a stormy night; on screen it is lifted towards daylight so the
  /// land, numbers and pieces read clearly: brighter, a touch more contrast and colour.
  static final _daylight = ColorFilter.matrix(_lift(gain: brightness, add: 14, saturation: 1.3));

  /// How much brighter the art is drawn (1 = as rendered).
  static const brightness = 1.6;

  static List<double> _lift({required double gain, required double add, required double saturation}) {
    // saturation around the luminance, then gain, then a small lift of the shadows
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final s = saturation, t = 1 - s;
    // the lift goes in by alpha, so where the layer is empty it stays empty (the scene behind
    // the table shows through clear, not hazed)
    List<double> row(double r, double g, double b) => [gain * r, gain * g, gain * b, add / 255, 0];
    return [
      ...row(t * lr + s, t * lg, t * lb),
      ...row(t * lr, t * lg + s, t * lb),
      ...row(t * lr, t * lg, t * lb + s),
      0,
      0,
      0,
      1,
      0,
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // the rendered sea is shown as rendered; the tiles and pieces are lifted to daylight
    if (!floating || inScene) _seaArt(canvas, size);
    final tiles = g.tiles.values.toList()..sort((a, b) => l.hex(a.hex).dy.compareTo(l.hex(b.hex).dy));
    canvas.saveLayer(Offset.zero & size, Paint()..colorFilter = _daylight);
    if (floating && !inScene) _seaArt(canvas, size);
    for (final t in tiles) {
      _tileArt(canvas, t);
    }
    for (final t in tiles) {
      _tileFinish(canvas, t);
    }
    canvas.restore();
    // the fortress's battlements, towers and lighthouses stand in front of the tiles' edges
    // (rendered with the sea, so shown as rendered)
    if (inScene) _sprite(canvas, 'ramparts', l.center);
    canvas.saveLayer(Offset.zero & size, Paint()..colorFilter = _daylight);
    _paintArt(canvas, size, tiles);
    canvas.restore();
    _targets(canvas);
  }

  void _paintArt(Canvas canvas, Size size, List<Tile> tiles) {
    _warning(canvas);
    for (final h in g.harbours) {
      _harbourBadge(canvas, h);
    }
    for (final t in tiles) {
      _plaque(canvas, t);
    }
    // Pieces, nearest the camera last.
    final pieces = <(double, VoidCallback)>[
      for (final MapEntry(key: e, value: p) in g.tunnels.entries) (l.side(e).dy, () => _tunnelArt(canvas, e, p)),
      for (final MapEntry(key: v, value: b) in g.buildings.entries) (l.corner(v).dy, () => _buildingArt(canvas, v, b)),
      for (final v in g.ruins) (l.corner(v).dy, () => _sprite(canvas, 'ruin', l.corner(v))),
      if (g.totem case final h?) (l.onHex(h, -0.42, -0.28).dy, () => _totemArt(canvas, h)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, draw) in pieces) {
      draw();
    }
  }

  /// Draws sprite [name] with its anchor on [at], [scale] times its natural board size.
  bool _sprite(Canvas c, String name, Offset at, {double scale = 1, Paint? paint}) {
    final s = art.sprites[name];
    if (s == null) return false;
    final k = u / s.ppu * scale;
    final w = s.image.width.toDouble(), h = s.image.height.toDouble();
    c.drawImageRect(
      s.image,
      Rect.fromLTWH(0, 0, w, h),
      Rect.fromLTWH(at.dx - s.ax * k, at.dy - s.ay * k, w * k, h * k),
      paint ?? _smooth,
    );
    return true;
  }

  void _seaArt(Canvas c, Size size) {
    const deep = Color(0xFF070B16); // the rendered open sea at its edges
    final s = art.sprites['sea'];
    if (inScene) {
      // the fortress and its surf on a clear picture: the scene's own sea shows round it
      if (s != null) _sprite(c, 'sea', l.center);
      return;
    }
    if (floating) {
      if (s == null) return;
      // fade over the box itself: the sea picture is larger than the box and would be cut by it
      final rect = Offset.zero & size;
      c.saveLayer(rect, Paint());
      _sprite(c, 'sea', l.center);
      c.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = RadialGradient(
            radius: 0.52,
            colors: [Colors.white, Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)],
            stops: const [0, 0.55, 1],
          ).createShader(rect),
      );
      c.restore();
      return;
    }
    c.drawRect(Offset.zero & size, Paint()..color = deep);
    if (s == null) return;
    final k = u / s.ppu;
    final rect = Rect.fromLTWH(l.center.dx - s.ax * k, l.center.dy - s.ay * k, s.image.width * k, s.image.height * k);
    _sprite(c, 'sea', l.center);
    // melt the picture's edges into the deep water around it
    c.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.62,
          colors: [deep.withValues(alpha: 0), deep.withValues(alpha: 0), deep],
          stops: const [0, 0.72, 1],
        ).createShader(rect),
    );
  }

  /// Which picture of a tile to show: flooded or under ash while its disaster is fresh.
  String _tileSprite(Tile t) {
    final key = IslesArt.terrainKey(t.terrain);
    return switch (IslesArt.scar(g, t)) {
      EventKind.flood => '${key}_flood',
      EventKind.volcano => '${key}_ash',
      _ => '${key}_normal',
    };
  }

  /// Finishes a tile like a cut board-game piece: a dark seam round it, a bevel catching the
  /// light along its top edges, and a faint glow of its terrain's colour just inside the edge,
  /// so each tile reads as one piece and its kind shows from afar.
  void _tileFinish(Canvas c, Tile t) {
    final centre = l.hex(t.hex);
    final edge = l.outline(t.hex);
    if (inScene) {
      // the fields are set into the rock like the slabs of one board: a dark groove where
      // one meets the next
      c.drawPath(
        _path(edge),
        Paint()
          ..color = const Color(0xFF0B0805).withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.024,
      );
      return;
    }
    Path inset(double k) => _path([for (final p in edge) centre + (p - centre) * k]);
    final box = _path(edge).getBounds();
    final hue = Look.terrain(t.terrain);
    c
      ..save()
      ..clipPath(_path(edge))
      ..drawPath(
        inset(0.97),
        Paint()
          ..color = hue.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.12
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.05),
      )
      ..drawPath(
        inset(0.975),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.035
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFFFF1D0).withValues(alpha: 0.45),
              const Color(0xFFFFF1D0).withValues(alpha: 0.05),
              Colors.black.withValues(alpha: 0.35),
            ],
          ).createShader(box),
      )
      ..restore()
      ..drawPath(
        _path(edge),
        Paint()
          ..color = const Color(0xFF1A120B).withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.022,
      );
  }

  void _tileArt(Canvas c, Tile t) {
    if (floating && !inScene) {
      _sprite(c, _tileSprite(t), l.hex(t.hex));
    } else {
      // the tile without its slab: cut along its southern edges (the rendered island below
      // gives the land its cliffs and shore), but keep all that stands up from it (trees, the
      // mountain), which may rise past its northern edges
      final face = _path(l.outline(t.hex));
      final box = face.getBounds();
      final above = Path.combine(
        PathOperation.union,
        face,
        Path()..addRect(Rect.fromLTRB(box.left, box.top - u * 3, box.right, box.center.dy)),
      );
      c
        ..save()
        ..clipPath(face)
        ..drawPaint(Paint()..color = const Color(0xFF2A2A1C))
        ..restore()
        ..save()
        ..clipPath(above);
      _sprite(c, _tileSprite(t), l.hex(t.hex));
      c.restore();
    }
    if (IslesArt.scar(g, t) == EventKind.flood) {
      // the storm sky's cold light lying on the water, so a flooded tile reads as water
      final shape = _path(l.outline(t.hex));
      final box = shape.getBounds();
      c.drawPath(
        shape,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF9FB6C6).withValues(alpha: 0.34),
              const Color(0xFF6F8796).withValues(alpha: 0.08),
              const Color(0xFF9FB6C6).withValues(alpha: 0.24),
            ],
            stops: const [0, 0.55, 1],
          ).createShader(box),
      );
    }
    // A disaster's pattern on the ground: shadowed while it makes nothing, gilded while double.
    final effect = t.activeEffect(g.round);
    if (effect == null || t.terrain.resource == null) return;
    final centre = l.hex(t.hex);
    final m = t.multiplier(g.round);
    if (m == 0) {
      // nothing grows: the tile lies in shadow
      c.drawPath(_path(l.outline(t.hex)), Paint()..color = const Color(0xFF05040A).withValues(alpha: 0.38));
    } else if (m == 2) {
      // a bounty: warm light over the land and a soft gilt edge
      final glow = Rect.fromCenter(center: centre, width: u * 2, height: u * 2 * l.squash);
      c
        ..drawOval(
          glow,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [const Color(0xFFFFB84A).withValues(alpha: 0.12), const Color(0x00FFB84A)],
            ).createShader(glow),
        )
        ..drawPath(
          _path([for (final p in l.outline(t.hex)) centre + (p - centre) * 0.95]),
          Paint()
            ..color = const Color(0xFFFFC84A).withValues(alpha: 0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.05
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.05),
        );
    }
  }

  /// The tile's number plaque, its number carved on it, the odds notched under it, and any
  /// disaster pattern beneath.
  void _plaque(Canvas c, Tile t) {
    final at = l.onHex(t.hex, 0, _plaqueAt);
    if (t.number case final n?) _token(c, at, n);
    final effect = t.activeEffect(g.round);
    if (effect != null && t.terrain.resource != null) {
      final m = t.multiplier(g.round);
      if (m != 1) _tag(c, at + Offset(u * 0.36, -u * 0.1), m);
      _patternBar(c, at + Offset(0, u * 0.3), effect);
    }
  }

  /// A number token lying on the tile: a cream disc with a raised rim, its number in dark
  /// ink and the odds as dots beneath; the busiest numbers (6, 8) on a red octagon.
  void _token(Canvas c, Offset at, int n) {
    final hot = n == 6 || n == 8;
    final r = u * 0.24;
    final depth = u * 0.045 * l.squash;
    Path shape(Offset centre) {
      if (!hot) return Path()..addOval(Rect.fromCenter(center: centre, width: r * 2, height: r * 2 * l.squash));
      return _path([
        for (var i = 0; i < 8; i++)
          centre +
              Offset(
                math.cos(math.pi / 8 + i * math.pi / 4) * r * 1.04,
                math.sin(math.pi / 8 + i * math.pi / 4) * r * 1.04 * l.squash,
              ),
      ]);
    }

    final face = hot ? const Color(0xFFB3261E) : const Color(0xFFEFE3C4);
    final side = hot ? const Color(0xFF6A120D) : const Color(0xFF9C8458);
    final rim = hot ? const Color(0xFFE9C46A) : const Color(0xFF7A5A2E);
    final ink = hot ? const Color(0xFFFFE7A8) : const Color(0xFF2B1D10);
    c
      ..drawPath(
        shape(at + Offset(u * 0.02, depth + u * 0.03)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.03),
      )
      ..drawPath(shape(at + Offset(0, depth)), Paint()..color = side)
      ..drawPath(
        shape(at),
        Paint()
          ..shader = ui.Gradient.linear(at - Offset(0, r * l.squash), at + Offset(0, r * l.squash), [
            Color.lerp(face, Colors.white, 0.18)!,
            face,
          ]),
      )
      ..drawPath(
        shape(at),
        Paint()
          ..color = rim
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.018,
      );
    // the number and the dots lie on the token, so they are squashed like the ground
    c
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(1, l.squash);
    final tp = TextPainter(
      text: TextSpan(
        text: '$n',
        style: TextStyle(
          fontFamily: 'Cinzel',
          fontSize: u * 0.27,
          height: 1,
          fontWeight: FontWeight.w700,
          color: ink,
          shadows: hot ? [Shadow(color: Colors.black.withValues(alpha: 0.6), offset: Offset(0, u * 0.01))] : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(-tp.width / 2, -tp.height * 0.66));
    final dots = Rules.pips(n);
    for (var i = 0; i < dots; i++) {
      c.drawCircle(Offset((i - (dots - 1) / 2) * u * 0.05, u * 0.13), u * 0.017, Paint()..color = ink);
    }
    c.restore();
  }

  /// This round's yield beside the plaque, cut in a small iron tag: ×2 in gold, ×0 in ash.
  void _tag(Canvas c, Offset at, int m) {
    final gold = m == 2;
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: at, width: u * 0.42, height: u * 0.26),
      Radius.circular(u * 0.07),
    );
    c
      ..drawRRect(box.shift(Offset(0, u * 0.025)), Paint()..color = Colors.black.withValues(alpha: 0.55))
      ..drawRRect(
        box,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gold ? const [Color(0xFF3A2A12), Color(0xFF1C140A)] : const [Color(0xFF3A1210), Color(0xFF1A0807)],
          ).createShader(box.outerRect),
      )
      ..drawRRect(
        box,
        Paint()
          ..color = gold ? const Color(0xFFD9A441) : const Color(0xFFC0473A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.016,
      );
    final tp = _carved(
      gold ? '×2' : '×0',
      u * 0.18,
      gold ? const Color(0xFFFFD27A) : const Color(0xFFFF8A7A),
      glow: true,
    );
    tp.paint(c, at - Offset(tp.width / 2, tp.height * 0.52));
  }

  /// The disaster's five rounds as studs on an iron bar, its colour at the end: an ember for
  /// double, a pale stud for normal, an empty socket for nothing; this round's stud is ringed.
  void _patternBar(Canvas c, Offset at, TileEffect e) {
    final boxes = e.pattern.boxes;
    final step = u * 0.085, r = u * 0.028;
    final width = step * (boxes.length - 1) + u * 0.13;
    final bar = RRect.fromRectAndRadius(
      Rect.fromCenter(center: at + Offset(u * 0.02, 0), width: width + u * 0.04, height: u * 0.1),
      Radius.circular(u * 0.05),
    );
    final cause = Look.event(e.cause);
    c
      ..drawRRect(bar.shift(Offset(0, u * 0.018)), Paint()..color = Colors.black.withValues(alpha: 0.55))
      ..drawRRect(bar, Paint()..color = const Color(0xFF15110D))
      ..drawRRect(
        bar,
        Paint()
          ..color = const Color(0xFF7D6440)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.012,
      );
    // the disaster's colour on the bar's end
    final cap = Offset(bar.left + u * 0.05, at.dy);
    c.drawCircle(cap, u * 0.026, Paint()..color = cause);
    final now = g.round - e.start;
    final first = cap.dx + u * 0.075;
    for (var i = 0; i < boxes.length; i++) {
      final p = Offset(first + i * step, at.dy);
      final past = i < now;
      final a = past ? 0.3 : 1.0;
      switch (boxes[i]) {
        case 0:
          c.drawCircle(p, r, Paint()..color = const Color(0xFF050404).withValues(alpha: a));
          c.drawCircle(
            p,
            r,
            Paint()
              ..color = const Color(0xFF6B3328).withValues(alpha: a)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.01,
          );
        case 2:
          if (!past) {
            c.drawCircle(
              p,
              r * 2.2,
              Paint()
                ..blendMode = BlendMode.plus
                ..shader = RadialGradient(
                  colors: [const Color(0xFFFF9A3C).withValues(alpha: 0.5), const Color(0x00FF9A3C)],
                ).createShader(Rect.fromCircle(center: p, radius: r * 2.2)),
            );
          }
          c.drawCircle(p, r * 1.1, Paint()..color = const Color(0xFFFFC14D).withValues(alpha: a));
        default:
          c.drawCircle(p, r * 0.8, Paint()..color = const Color(0xFFCFC3A8).withValues(alpha: a));
      }
      if (i == now) {
        c.drawCircle(
          p,
          r * 1.75,
          Paint()
            ..color = const Color(0xFFEDE3CB)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.012,
        );
      }
    }
  }

  TextPainter _carved(String text, double size, Color ink, {bool glow = false}) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Cinzel',
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w700,
        color: ink,
        shadows: [
          Shadow(color: Colors.black.withValues(alpha: 0.9), offset: Offset(0, size * 0.05), blurRadius: size * 0.06),
          if (glow) Shadow(color: const Color(0xFFFF7A1A).withValues(alpha: 0.8), blurRadius: size * 0.35),
        ],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  void _harbourBadge(Canvas c, Harbour h) {
    final rel = art.badges[h.side];
    final Offset at;
    if (rel != null) {
      at = l.center + rel * u;
    } else {
      final land = h.land(g.tiles);
      final sea = h.side.a == land ? h.side.b : h.side.a;
      at = l.side(h.side) + (l.hex(sea) - l.side(h.side)) * 0.55 + l.lift(-0.1);
    }
    final r = u * 0.2;
    // two plank bridges, one to each corner the harbour serves, like a Catan port (in the
    // scene the rendered fortress has a gate and a jetty there instead)
    for (final v in inScene ? const <Vertex>[] : h.side.ends) {
      final end = l.corner(v);
      final from = at + (end - at) * (r / (end - at).distance);
      _bridge(c, from, end);
    }
    c
      ..drawCircle(at + Offset(0, r * 0.12), r * 1.08, Paint()..color = Colors.black.withValues(alpha: 0.5))
      ..drawCircle(
        at,
        r,
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0xFF2A241D), Color(0xFF14110D)],
          ).createShader(Rect.fromCircle(center: at, radius: r)),
      )
      ..drawCircle(
        at,
        r,
        Paint()
          ..color = const Color(0xFF9C7A45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.03,
      );
    if (h.resource case final res?) {
      if (art.sprites['res_${res.name}'] case final s?) {
        final d = r * 1.25;
        final box = Rect.fromCenter(center: at - Offset(0, r * 0.25), width: d, height: d);
        c.drawImageRect(s.image, Offset.zero & Size(s.image.width.toDouble(), s.image.height.toDouble()), box, _smooth);
      } else {
        _icon(c, Look.resourceIcon(res), at - Offset(0, r * 0.28), r * 0.95, Look.resource(res));
      }
      _text(c, '2:1', at + Offset(0, r * 0.5), r * 0.5, const Color(0xFFEDE3CB));
    } else {
      _text(c, '3:1', at, r * 0.72, const Color(0xFFEDE3CB));
    }
  }

  /// A hanging rope bridge from a harbour's quay to a corner it serves: weathered planks
  /// slung between two ropes that sag towards the middle, a post at each end, and its shadow
  /// on the water below.
  void _bridge(Canvas c, Offset a, Offset b) {
    final d = b - a;
    final len = d.distance;
    if (len < 1) return;
    final n = Offset(-d.dy, d.dx) / len;
    final w = u * 0.06;
    final sag = u * 0.05;
    // a point on the deck, [t] from a to b, [side] across (-1 to 1): it sags in the middle
    Offset deck(double t, double side) => a + d * t + n * (w * side) + Offset(0, sag * 4 * t * (1 - t));
    // its shadow, cast down onto the water
    final shadow = Path()..moveTo(a.dx, a.dy + w * 1.6);
    for (var i = 0; i <= 12; i++) {
      final p = deck(i / 12, 1) + Offset(0, w * 1.6 + sag * 0.6);
      shadow.lineTo(p.dx, p.dy);
    }
    for (var i = 12; i >= 0; i--) {
      final p = deck(i / 12, -1) + Offset(0, w * 1.6 + sag * 0.6);
      shadow.lineTo(p.dx, p.dy);
    }
    c.drawPath(
      shadow..close(),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.4),
    );
    // planks: each its own shade of old wood, with gaps between
    final count = math.max(4, (len / (w * 0.62)).floor());
    for (var i = 0; i < count; i++) {
      final t0 = (i + 0.12) / count, t1 = (i + 0.88) / count;
      final plank = Path()
        ..moveTo(deck(t0, -1).dx, deck(t0, -1).dy)
        ..lineTo(deck(t0, 1).dx, deck(t0, 1).dy)
        ..lineTo(deck(t1, 1).dx, deck(t1, 1).dy)
        ..lineTo(deck(t1, -1).dx, deck(t1, -1).dy)
        ..close();
      final shade = ((i * 37 + len.round()) % 5) / 5;
      c
        ..drawPath(plank, Paint()..color = Color.lerp(const Color(0xFF6E4C2A), const Color(0xFF9A7446), shade)!)
        ..drawPath(
          plank,
          Paint()
            ..color = const Color(0xFF2A1A0C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, u * 0.005),
        );
    }
    // the two hand ropes, a little above the deck, and the posts they hang from
    final rope = Paint()
      ..color = const Color(0xFFC9AE7C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, u * 0.011)
      ..strokeCap = StrokeCap.round;
    final up = l.lift(0.07);
    for (final side in [-1.15, 1.15]) {
      final r = Path()..moveTo((deck(0, side) + up).dx, (deck(0, side) + up).dy);
      for (var i = 1; i <= 12; i++) {
        final p = deck(i / 12, side) + up;
        r.lineTo(p.dx, p.dy);
      }
      c.drawPath(r, rope);
      for (final t in [0.0, 1.0]) {
        final foot = deck(t, side);
        c
          ..drawLine(
            foot,
            foot + up + l.lift(0.02),
            Paint()
              ..color = const Color(0xFF3B2614)
              ..strokeWidth = math.max(1.5, u * 0.022)
              ..strokeCap = StrokeCap.round,
          )
          ..drawCircle(foot + up + l.lift(0.02), math.max(1.0, u * 0.012), Paint()..color = const Color(0xFF5A3C20));
      }
    }
    // the hangers from each rope down to the deck, every other plank
    final hanger = Paint()
      ..color = const Color(0xFFB39466).withValues(alpha: 0.8)
      ..strokeWidth = math.max(0.6, u * 0.004);
    for (var i = 1; i < count; i += 2) {
      final t = i / count;
      for (final side in [-1.15, 1.15]) {
        c.drawLine(deck(t, side), deck(t, side) + up, hanger);
      }
    }
  }

  void _tunnelArt(Canvas c, Edge e, int owner) {
    final ends = e.ends;
    // the side's direction on the ground, in the art's frame (y north): 30, 90 or 150 degrees
    final a = _world(ends[0]), b = _world(ends[1]);
    var deg = math.atan2(-(b.dy - a.dy), b.dx - a.dx) * 180 / math.pi;
    deg = (deg % 180 + 180) % 180;
    final turn = [30, 90, 150].reduce((x, y) => (deg - x).abs() <= (deg - y).abs() ? x : y);
    final colour = IslesArt.colours[owner % IslesArt.colours.length];
    if (!_sprite(c, 'tunnel${turn}_$colour', l.side(e))) _tunnel(c, e, Look.player(owner));
  }

  /// A corner's position in world units from the board's centre (y southward).
  Offset _world(Vertex v) {
    Offset h(Hex x) => Offset(_sqrt3 * (x.q + x.r / 2), 1.5 * x.r);
    return (h(v.a) + h(v.b) + h(v.c)) / 3;
  }

  void _buildingArt(Canvas c, Vertex v, Building b) {
    final colour = IslesArt.colours[b.owner % IslesArt.colours.length];
    final name = '${b.stronghold ? 'stronghold' : 'bunker'}${b.home ? '_home' : ''}_$colour';
    if (!_sprite(c, name, l.corner(v))) _building(c, l.corner(v), b);
    if (b.warded) _ward(c, l.corner(v));
  }

  void _totemArt(Canvas c, Hex h) {
    final at = l.onHex(h, -0.42, -0.28);
    // a cold spirit-light pooled under the idol: the storm will find this tile
    final glow = Rect.fromCenter(center: at, width: u * 0.9, height: u * 0.9 * l.squash);
    c.drawOval(
      glow,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFF4DFFD2).withValues(alpha: 0.45), const Color(0xFF4DFFD2).withValues(alpha: 0)],
        ).createShader(glow),
    );
    if (!_sprite(c, 'totem', at, scale: 1.35)) _totem(c);
  }

  @override
  void _warning(Canvas c) {
    final next = g.next;
    if (next == null || next.kind == EventKind.apocalypse) return;
    final colour = Look.event(next.kind);
    for (final h in g.nextTiles) {
      // the coming disaster seeps in from the tile's edges
      final shape = _path(l.outline(h));
      c
        ..save()
        ..clipPath(shape)
        ..drawPath(shape, Paint()..color = colour.withValues(alpha: 0.035))
        ..drawPath(
          shape,
          Paint()
            ..color = colour.withValues(alpha: 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.14
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.07),
        )
        ..drawPath(
          shape,
          Paint()
            ..color = Color.lerp(colour, Colors.white, 0.3)!
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.045,
        )
        ..restore();
      if (next.kind == EventKind.flood) {
        // a wave mark on every tile the sea will take, plain against any art
        final at = l.onHex(h, -0.42, -0.2);
        final r = u * 0.15;
        c
          ..drawCircle(at + Offset(0, r * 0.15), r * 1.1, Paint()..color = Colors.black.withValues(alpha: 0.55))
          ..drawCircle(at, r, Paint()..color = const Color(0xFF0B2A3C))
          ..drawCircle(
            at,
            r,
            Paint()
              ..color = colour
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.022,
          );
        _icon(c, Icons.waves, at, r * 1.3, const Color(0xFF9BE3FF));
      }
    }
    if (next.crater case final crater?) {
      final at = l.onHex(crater, 0.45, -0.45);
      final glow = Rect.fromCenter(center: at, width: u * 0.9, height: u * 0.9 * l.squash);
      c.drawOval(
        glow,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [const Color(0xFFFF6A1A).withValues(alpha: 0.5), const Color(0x00FF6A1A)],
          ).createShader(glow),
      );
      final r = u * 0.17;
      c
        ..drawCircle(at + Offset(0, r * 0.15), r * 1.1, Paint()..color = Colors.black.withValues(alpha: 0.55))
        ..drawCircle(
          at,
          r,
          Paint()
            ..shader = const RadialGradient(
              colors: [Color(0xFF3A1608), Color(0xFF120806)],
            ).createShader(Rect.fromCircle(center: at, radius: r)),
        )
        ..drawCircle(
          at,
          r,
          Paint()
            ..color = const Color(0xFFB4561E)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.02,
        );
      _icon(c, Icons.volcano, at - Offset(0, r * 0.05), r * 1.2, const Color(0xFFFF9A3C));
    }
  }

  @override
  void _targets(Canvas c) {
    const light = Color(0xFFFFE7B0);
    final glow = Paint()
      ..color = light.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.06
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.04);
    final ring = Paint()
      ..color = light
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.025;
    for (final v in targets.corners) {
      final r = Rect.fromCenter(center: l.corner(v), width: u * 0.36, height: u * 0.36 * l.squash);
      c
        ..drawOval(r, Paint()..color = const Color(0xFF2A1E10).withValues(alpha: 0.55))
        ..drawOval(r, Paint()..color = light.withValues(alpha: 0.3))
        ..drawOval(r, glow)
        ..drawOval(r, ring);
    }
    for (final e in targets.sides) {
      final ends = e.ends;
      final a = l.corner(ends[0]), b = l.corner(ends[1]);
      final from = a + (b - a) * 0.22, to = b + (a - b) * 0.22;
      c
        ..drawLine(
          from,
          to,
          Paint()
            ..color = light.withValues(alpha: 0.5)
            ..strokeWidth = u * 0.12
            ..strokeCap = StrokeCap.round
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.04),
        )
        ..drawLine(
          from,
          to,
          Paint()
            ..color = light
            ..strokeWidth = u * 0.035
            ..strokeCap = StrokeCap.round,
        );
    }
    for (final MapEntry(key: h, value: label) in targets.tiles.entries) {
      final centre = l.hex(h);
      final inner = _path([for (final p in l.outline(h)) centre + (p - centre) * 0.92]);
      if (label.isEmpty) {
        // a quiet outline: the tile stays readable, it is only a place you may move to
        c.drawPath(
          inner,
          Paint()
            ..color = light.withValues(alpha: 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = u * 0.018,
        );
        continue;
      }
      if (label == BoardTargets.steal) {
        // a rival to rob here: an ember rim and a faint warm wash, no label over the tile
        const ember = Color(0xFFFF7A3C);
        c
          ..drawPath(inner, Paint()..color = ember.withValues(alpha: 0.14))
          ..drawPath(
            inner,
            Paint()
              ..color = ember.withValues(alpha: 0.6)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.09
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.05),
          )
          ..drawPath(
            inner,
            Paint()
              ..color = const Color(0xFFFFB07A)
              ..style = PaintingStyle.stroke
              ..strokeWidth = u * 0.04,
          );
        continue;
      }
      c
        ..drawPath(inner, glow)
        ..drawPath(inner, ring);
      _tileMark(c, l.onHex(h, 0.32, -0.32), label, light);
    }
  }
}
