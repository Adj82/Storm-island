/// The faces of the cards: resource cards and lore cards, drawn as small framed paintings in
/// bronze and dark wood. Everything is painted on one canvas per card (no layered widgets), so
/// a hand of cards is cheap to draw and the same painting is used for the cards in flight.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'art.dart';
import 'look.dart';

/// Each lore card's own colour: the light its picture is lit by.
Color loreHue(DevCard c) => switch (c) {
  DevCard.ward => const Color(0xFF8CC8F2),
  DevCard.totem => const Color(0xFF4DD9B5),
  DevCard.relic => const Color(0xFFF0C35A),
  DevCard.masons => const Color(0xFFD08A4E),
  DevCard.bounty => const Color(0xFFE8B23A),
  DevCard.tribute => const Color(0xFFC98BE0),
  DevCard.earthshaker => const Color(0xFFE5533A),
  DevCard.tideTurner => const Color(0xFF56D4E8),
  DevCard.stormHarvest => const Color(0xFFB8D86A),
  DevCard.riseFromAsh => const Color(0xFFF2A65A),
  DevCard.secretPassage => const Color(0xFF9C8CF0),
  DevCard.hiddenCove => const Color(0xFF3FA7D6),
};

/// Each family of lore cards has its own colour: the gems in the card's corners.
Color familyHue(LoreFamily f) => switch (f) {
  LoreFamily.storm => const Color(0xFFFF8A50),
  LoreFamily.spirit => const Color(0xFF4DD9B5),
  LoreFamily.earth => const Color(0xFFC9874A),
  LoreFamily.sea => const Color(0xFF5AA8F0),
  LoreFamily.relic => const Color(0xFFF0C35A),
};

/// One card, [count] in the corner (none when null), dimmed when [dim].
class CardFace extends StatelessWidget {
  const CardFace.resource(
    Resource this.resource, {
    super.key,
    this.count,
    this.width = 58,
    this.corner,
    this.dim = false,
  }) : lore = null;

  const CardFace.lore(DevCard this.lore, {super.key, this.count, this.width = 58, this.dim = false})
    : resource = null,
      corner = null;

  final Resource? resource;
  final DevCard? lore;
  final int? count;
  final double width;

  /// A note in the top-left corner (a harbour rate).
  final String? corner;
  final bool dim;

  static const aspect = 1.4;

  @override
  Widget build(BuildContext context) {
    final art = IslesArt.instance;
    return ListenableBuilder(
      listenable: art,
      builder: (context, _) =>
          CustomPaint(size: Size(width, width * aspect), painter: _CardPainter(resource, lore, count, corner, dim)),
    );
  }
}

class _CardPainter extends CustomPainter {
  _CardPainter(this.resource, this.lore, this.count, this.corner, this.dim);
  final Resource? resource;
  final DevCard? lore;
  final int? count;
  final String? corner;
  final bool dim;

  @override
  void paint(Canvas c, Size size) {
    final alpha = dim ? 0.45 : (count == 0 ? 0.35 : 1.0);
    paintCard(c, Offset.zero & size, resource: resource, lore: lore, alpha: alpha);
    final w = size.width;
    if (count case final n?) {
      // the count on a small bronze seal in the top-right corner
      final at = Offset(w * 0.8, w * 0.2);
      final r = w * 0.17;
      c
        ..drawCircle(at + Offset(0, r * 0.12), r * 1.05, Paint()..color = Colors.black.withValues(alpha: 0.6 * alpha))
        ..drawCircle(
          at,
          r,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.3, -0.4),
              colors: [
                const Color(0xFFF2D28A).withValues(alpha: alpha),
                const Color(0xFF8A5F22).withValues(alpha: alpha),
              ],
            ).createShader(Rect.fromCircle(center: at, radius: r)),
        );
      _text(c, '$n', at, r * 1.25, const Color(0xFF2A1A08).withValues(alpha: alpha), weight: FontWeight.w900);
    }
    if (corner case final note?) {
      _text(c, note, Offset(w * 0.24, w * 0.18), w * 0.17, Look.parchment.withValues(alpha: alpha));
    }
  }

  @override
  bool shouldRepaint(_CardPainter old) =>
      old.resource != resource ||
      old.lore != lore ||
      old.count != count ||
      old.corner != corner ||
      old.dim != dim ||
      true; // the art may have just loaded (cheap: hands repaint rarely)
}

/// Paints a whole card into [box]: frame, lit window, emblem and name ribbon.
void paintCard(Canvas c, Rect box, {Resource? resource, DevCard? lore, double alpha = 1}) {
  final w = box.width;
  final hue = resource != null ? Look.resource(resource) : loreHue(lore!);
  final radius = Radius.circular(w * 0.1);
  final card = RRect.fromRectAndRadius(box, radius);
  Color a(Color x) => x.withValues(alpha: x.a * alpha);

  // the card's body: dark wood, warmed at the top by its colour
  c
    ..drawRRect(card.shift(Offset(0, w * 0.04)), Paint()..color = a(Colors.black.withValues(alpha: 0.55)))
    ..drawRRect(
      card,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [a(Color.lerp(const Color(0xFF2A2018), hue, 0.22)!), a(const Color(0xFF110C08))],
        ).createShader(box),
    );

  // the picture window: an arch lit from inside in the card's colour
  final win = Rect.fromLTRB(box.left + w * 0.11, box.top + w * 0.11, box.right - w * 0.11, box.top + box.height * 0.7);
  final arch = Path()
    ..moveTo(win.left, win.bottom)
    ..lineTo(win.left, win.top + win.width * 0.42)
    ..arcToPoint(Offset(win.right, win.top + win.width * 0.42), radius: Radius.circular(win.width / 2))
    ..lineTo(win.right, win.bottom)
    ..close();
  c
    ..save()
    ..clipPath(arch)
    ..drawRect(
      win,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.1),
          radius: 0.85,
          colors: [
            a(Color.lerp(hue, Colors.white, 0.25)!.withValues(alpha: 0.75)),
            a(Color.lerp(hue, Colors.black, 0.75)!),
          ],
        ).createShader(win),
    );
  // soft rays behind the emblem
  final centre = win.center + Offset(0, win.height * 0.04);
  final ray = Paint()..color = a(Colors.white.withValues(alpha: 0.07));
  for (var i = 0; i < 12; i++) {
    final t0 = i / 12 * math.pi * 2, t1 = t0 + math.pi / 24;
    c.drawPath(
      Path()
        ..moveTo(centre.dx, centre.dy)
        ..lineTo(centre.dx + math.cos(t0) * w, centre.dy + math.sin(t0) * w)
        ..lineTo(centre.dx + math.cos(t1) * w, centre.dy + math.sin(t1) * w)
        ..close(),
      ray,
    );
  }
  final s = win.width * 0.78;
  if (resource != null) {
    _resourceEmblem(c, centre, s, resource, alpha);
  } else {
    _loreEmblem(c, centre, s, lore!, hue, alpha);
  }
  c.restore();
  // the window's bronze edge
  c.drawPath(
    arch,
    Paint()
      ..color = a(const Color(0xFF6B4E25))
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.025,
  );

  // the frame: a bright bronze edge and a fine inner line, with a diamond at each corner
  final metal = Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        a(const Color(0xFFF3D493)),
        a(const Color(0xFFB07D34)),
        a(const Color(0xFF6E4A1C)),
        a(const Color(0xFFD9AC5C)),
      ],
      stops: const [0, 0.35, 0.7, 1],
    ).createShader(box)
    ..style = PaintingStyle.stroke
    ..strokeWidth = w * 0.04;
  c.drawRRect(card.deflate(w * 0.02), metal);
  c.drawRRect(
    card.deflate(w * 0.07),
    Paint()
      ..color = a(hue.withValues(alpha: 0.55))
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, w * 0.008),
  );
  // a lore card's corner gems show its family
  final gem = Paint()..color = a(lore == null ? const Color(0xFFE8C27A) : familyHue(lore.family));
  for (final p in [
    box.topLeft + Offset(w * 0.07, w * 0.07),
    box.topRight + Offset(-w * 0.07, w * 0.07),
    box.bottomLeft + Offset(w * 0.07, -w * 0.07),
    box.bottomRight + Offset(-w * 0.07, -w * 0.07),
  ]) {
    final d = w * 0.035;
    c.drawPath(
      Path()
        ..moveTo(p.dx, p.dy - d)
        ..lineTo(p.dx + d, p.dy)
        ..lineTo(p.dx, p.dy + d)
        ..lineTo(p.dx - d, p.dy)
        ..close(),
      gem,
    );
  }

  // the name on a ribbon
  final name = resource?.label ?? _shortName(lore!);
  final ribbonY = box.top + box.height * 0.82;
  final rw = w * 0.86, rh = w * 0.22;
  final ribbon = Path()
    ..moveTo(box.center.dx - rw / 2, ribbonY - rh / 2)
    ..lineTo(box.center.dx + rw / 2, ribbonY - rh / 2)
    ..lineTo(box.center.dx + rw / 2 - rh * 0.3, ribbonY)
    ..lineTo(box.center.dx + rw / 2, ribbonY + rh / 2)
    ..lineTo(box.center.dx - rw / 2, ribbonY + rh / 2)
    ..lineTo(box.center.dx - rw / 2 + rh * 0.3, ribbonY)
    ..close();
  c
    ..drawPath(
      ribbon,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [a(Color.lerp(hue, Colors.black, 0.45)!), a(Color.lerp(hue, Colors.black, 0.7)!)],
        ).createShader(Rect.fromCenter(center: Offset(box.center.dx, ribbonY), width: rw, height: rh)),
    )
    ..drawPath(
      ribbon,
      Paint()
        ..color = a(const Color(0xFFD9AC5C))
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, w * 0.012),
    );
  _text(c, name.toUpperCase(), Offset(box.center.dx, ribbonY), rh * 0.62, a(Look.parchment), maxWidth: rw - rh * 0.6);
}

String _shortName(DevCard c) => switch (c) {
  DevCard.ward => 'Ward',
  DevCard.totem => 'Totem',
  DevCard.relic => 'Relic',
  DevCard.masons => 'Masons',
  DevCard.bounty => 'Bounty',
  DevCard.tribute => 'Tribute',
  DevCard.earthshaker => 'Shaker',
  DevCard.tideTurner => 'Tide',
  DevCard.stormHarvest => 'Harvest',
  DevCard.riseFromAsh => 'Rise',
  DevCard.secretPassage => 'Secret',
  DevCard.hiddenCove => 'Cove',
};

void _text(
  Canvas c,
  String text,
  Offset at,
  double size,
  Color colour, {
  FontWeight weight = FontWeight.w700,
  double? maxWidth,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Cinzel',
        fontSize: size,
        fontWeight: weight,
        color: colour,
        height: 1,
        letterSpacing: size * 0.04,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final squeeze = maxWidth != null && tp.width > maxWidth ? maxWidth / tp.width : 1.0;
  c
    ..save()
    ..translate(at.dx, at.dy)
    ..scale(squeeze, 1);
  tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
  c.restore();
}

void _resourceEmblem(Canvas c, Offset at, double s, Resource r, double alpha) {
  final sprite = IslesArt.instance.sprites['res_${r.name}'];
  // a pool of light under it
  c.drawOval(
    Rect.fromCenter(center: at + Offset(0, s * 0.38), width: s * 0.9, height: s * 0.2),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.35 * alpha)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.05),
  );
  if (sprite != null) {
    final d = s * 1.25;
    c.drawImageRect(
      sprite.image,
      Offset.zero & Size(sprite.image.width.toDouble(), sprite.image.height.toDouble()),
      Rect.fromCenter(center: at, width: d, height: d),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, alpha),
    );
    return;
  }
  final icon = Look.resourceIcon(r);
  final tp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: s * 0.8,
        color: Colors.white.withValues(alpha: alpha),
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
}

/// The lore cards' pictures, drawn in a box [s] wide around [at].
void _loreEmblem(Canvas c, Offset at, double s, DevCard card, Color hue, double alpha) {
  Color a(Color x) => x.withValues(alpha: x.a * alpha);
  Paint fill(
    List<Color> colours,
    Rect r, {
    Alignment begin = Alignment.topCenter,
    Alignment end = Alignment.bottomCenter,
  }) =>
      Paint()..shader = LinearGradient(begin: begin, end: end, colors: [for (final x in colours) a(x)]).createShader(r);
  Paint line(Color colour, double width) => Paint()
    ..color = a(colour)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  // the glow behind every emblem
  c.drawCircle(
    at,
    s * 0.5,
    Paint()
      ..shader = RadialGradient(
        colors: [a(hue.withValues(alpha: 0.55)), a(hue.withValues(alpha: 0))],
      ).createShader(Rect.fromCircle(center: at, radius: s * 0.5)),
  );
  final box = Rect.fromCenter(center: at, width: s, height: s);
  switch (card) {
    case DevCard.ward:
      // a heater shield of blue steel, a storm rune on it
      final shield = Path()
        ..moveTo(at.dx - s * 0.32, at.dy - s * 0.36)
        ..quadraticBezierTo(at.dx, at.dy - s * 0.44, at.dx + s * 0.32, at.dy - s * 0.36)
        ..lineTo(at.dx + s * 0.32, at.dy - s * 0.02)
        ..quadraticBezierTo(at.dx + s * 0.3, at.dy + s * 0.3, at.dx, at.dy + s * 0.44)
        ..quadraticBezierTo(at.dx - s * 0.3, at.dy + s * 0.3, at.dx - s * 0.32, at.dy - s * 0.02)
        ..close();
      c
        ..drawPath(shield.shift(Offset(0, s * 0.03)), Paint()..color = a(Colors.black54))
        ..drawPath(shield, fill(const [Color(0xFF5E8FB8), Color(0xFF1C3550)], box))
        ..drawPath(shield, line(const Color(0xFFE2EEF8), s * 0.04));
      c.drawPath(
        Path()
          ..moveTo(at.dx + s * 0.06, at.dy - s * 0.26)
          ..lineTo(at.dx - s * 0.1, at.dy + s * 0.02)
          ..lineTo(at.dx + s * 0.03, at.dy + s * 0.02)
          ..lineTo(at.dx - s * 0.06, at.dy + s * 0.28),
        line(const Color(0xFFFFF4C8), s * 0.05),
      );
    case DevCard.totem:
      // a carved pole of three faces under spread wings
      final pole = Rect.fromCenter(center: at + Offset(0, s * 0.06), width: s * 0.28, height: s * 0.76);
      c.drawRRect(
        RRect.fromRectAndRadius(pole, Radius.circular(s * 0.04)),
        fill(
          const [Color(0xFF9A6A3C), Color(0xFF4A2E16)],
          pole,
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      );
      final wing = Path()
        ..moveTo(at.dx, at.dy - s * 0.3)
        ..quadraticBezierTo(at.dx - s * 0.3, at.dy - s * 0.48, at.dx - s * 0.46, at.dy - s * 0.24)
        ..quadraticBezierTo(at.dx - s * 0.26, at.dy - s * 0.28, at.dx, at.dy - s * 0.18)
        ..quadraticBezierTo(at.dx + s * 0.26, at.dy - s * 0.28, at.dx + s * 0.46, at.dy - s * 0.24)
        ..quadraticBezierTo(at.dx + s * 0.3, at.dy - s * 0.48, at.dx, at.dy - s * 0.3)
        ..close();
      c.drawPath(wing, fill(const [Color(0xFF3FBFA0), Color(0xFF14604E)], box));
      for (var i = 0; i < 3; i++) {
        final y = at.dy - s * 0.1 + i * s * 0.22;
        final eye = Paint()..color = a(const Color(0xFF7FFFE0));
        c
          ..drawLine(
            Offset(pole.left, y + s * 0.09),
            Offset(pole.right, y + s * 0.09),
            line(const Color(0xFF2A180A), s * 0.02),
          )
          ..drawCircle(Offset(at.dx - s * 0.06, y), s * 0.025, eye)
          ..drawCircle(Offset(at.dx + s * 0.06, y), s * 0.025, eye)
          ..drawLine(
            Offset(at.dx - s * 0.05, y + s * 0.05),
            Offset(at.dx + s * 0.05, y + s * 0.05),
            line(const Color(0xFF2A180A), s * 0.02),
          );
      }
    case DevCard.relic:
      // a jewelled crown
      final crown = Path()
        ..moveTo(at.dx - s * 0.36, at.dy + s * 0.2)
        ..lineTo(at.dx - s * 0.4, at.dy - s * 0.2)
        ..lineTo(at.dx - s * 0.18, at.dy - s * 0.02)
        ..lineTo(at.dx, at.dy - s * 0.32)
        ..lineTo(at.dx + s * 0.18, at.dy - s * 0.02)
        ..lineTo(at.dx + s * 0.4, at.dy - s * 0.2)
        ..lineTo(at.dx + s * 0.36, at.dy + s * 0.2)
        ..close();
      c
        ..drawPath(crown.shift(Offset(0, s * 0.03)), Paint()..color = a(Colors.black54))
        ..drawPath(crown, fill(const [Color(0xFFFFE9A8), Color(0xFFC08A26), Color(0xFF7A5414)], box))
        ..drawPath(crown, line(const Color(0xFFFFF4D0), s * 0.025))
        ..drawRect(
          Rect.fromLTRB(at.dx - s * 0.37, at.dy + s * 0.18, at.dx + s * 0.37, at.dy + s * 0.3),
          fill(const [Color(0xFFE6B84E), Color(0xFF8A5F1A)], box),
        );
      for (final (dx, colour) in [(-0.4, 0xFFE0405A), (0.0, 0xFF4AA8FF), (0.4, 0xFF40D080)]) {
        final tip = Offset(at.dx + s * dx, at.dy - s * (dx == 0 ? 0.32 : 0.2));
        c.drawCircle(tip, s * 0.045, Paint()..color = a(Color(colour)));
      }
      c.drawCircle(at + Offset(0, s * 0.24), s * 0.05, Paint()..color = a(const Color(0xFFE0405A)));
    case DevCard.masons:
      // two crossed picks before a dark passage mouth
      final mouth = Path()
        ..moveTo(at.dx - s * 0.3, at.dy + s * 0.36)
        ..lineTo(at.dx - s * 0.3, at.dy)
        ..arcToPoint(Offset(at.dx + s * 0.3, at.dy), radius: Radius.circular(s * 0.3))
        ..lineTo(at.dx + s * 0.3, at.dy + s * 0.36)
        ..close();
      c
        ..drawPath(mouth, Paint()..color = a(const Color(0xFF120A06)))
        ..drawPath(mouth, line(const Color(0xFF8A6A48), s * 0.05));
      for (final side in [-1.0, 1.0]) {
        final from = at + Offset(side * s * 0.34, s * 0.36), to = at + Offset(-side * s * 0.22, -s * 0.3);
        c.drawLine(from, to, line(const Color(0xFFB98A52), s * 0.06));
        final head = Path()
          ..moveTo(to.dx - side * s * 0.2, to.dy + s * 0.1)
          ..quadraticBezierTo(to.dx, to.dy - s * 0.1, to.dx + side * s * 0.16, to.dy - s * 0.12);
        c.drawPath(head, line(const Color(0xFFCFD6DC), s * 0.06));
      }
    case DevCard.bounty:
      // an open chest spilling gold
      final body = Rect.fromCenter(center: at + Offset(0, s * 0.16), width: s * 0.7, height: s * 0.34);
      final lid = Path()
        ..moveTo(body.left, body.top)
        ..lineTo(body.left + s * 0.06, body.top - s * 0.28)
        ..lineTo(body.right - s * 0.06, body.top - s * 0.28)
        ..lineTo(body.right, body.top)
        ..close();
      c
        ..drawPath(lid, fill(const [Color(0xFF6A4320), Color(0xFF3A220E)], box))
        ..drawPath(lid, line(const Color(0xFFD9AC5C), s * 0.025));
      for (var i = 0; i < 7; i++) {
        final p = Offset(body.left + s * 0.1 + i * s * 0.085, body.top - s * (0.02 + 0.05 * math.sin(i * 1.3).abs()));
        c
          ..drawCircle(p, s * 0.06, Paint()..color = a(const Color(0xFFF2C14A)))
          ..drawCircle(p, s * 0.06, line(const Color(0xFF9A6A14), s * 0.012));
      }
      c
        ..drawRect(body, fill(const [Color(0xFF7A4E26), Color(0xFF40260F)], body))
        ..drawRect(body, line(const Color(0xFFD9AC5C), s * 0.03))
        ..drawRect(
          Rect.fromCenter(center: body.center, width: s * 0.1, height: s * 0.12),
          Paint()..color = a(const Color(0xFFD9AC5C)),
        );
      for (final p in [at + Offset(s * 0.3, s * 0.4), at + Offset(-s * 0.32, s * 0.42)]) {
        c.drawCircle(p, s * 0.05, Paint()..color = a(const Color(0xFFF2C14A)));
      }
    case DevCard.tribute:
      // a balance, weighed down on one side with coins
      final gold = line(const Color(0xFFE6C070), s * 0.04);
      final beamL = at + Offset(-s * 0.36, -s * 0.16), beamR = at + Offset(s * 0.36, -s * 0.24);
      c
        ..drawLine(at + Offset(0, -s * 0.32), at + Offset(0, s * 0.36), gold)
        ..drawLine(at + Offset(-s * 0.18, s * 0.38), at + Offset(s * 0.18, s * 0.38), gold)
        ..drawLine(beamL, beamR, gold)
        ..drawCircle(at + Offset(0, -s * 0.34), s * 0.05, Paint()..color = a(const Color(0xFFE6C070)));
      for (final (end, drop) in [(beamL, 0.24), (beamR, 0.18)]) {
        final pan = end + Offset(0, s * drop);
        c
          ..drawLine(end, pan + Offset(-s * 0.12, 0), line(const Color(0xFFB89040), s * 0.015))
          ..drawLine(end, pan + Offset(s * 0.12, 0), line(const Color(0xFFB89040), s * 0.015))
          ..drawArc(
            Rect.fromCenter(center: pan, width: s * 0.26, height: s * 0.14),
            0,
            math.pi,
            true,
            Paint()..color = a(const Color(0xFFC99A3A)),
          );
      }
      for (var i = 0; i < 3; i++) {
        c.drawCircle(
          beamL + Offset(-s * 0.06 + i * s * 0.06, s * 0.2 - (i == 1 ? s * 0.05 : 0)),
          s * 0.045,
          Paint()..color = a(const Color(0xFFFFD86A)),
        );
      }
    case DevCard.earthshaker:
      // a smoking cone on cracked ground, its fire leaning aside
      final cone = Path()
        ..moveTo(at.dx - s * 0.42, at.dy + s * 0.3)
        ..lineTo(at.dx - s * 0.1, at.dy - s * 0.2)
        ..lineTo(at.dx + s * 0.1, at.dy - s * 0.2)
        ..lineTo(at.dx + s * 0.42, at.dy + s * 0.3)
        ..close();
      c
        ..drawPath(cone.shift(Offset(0, s * 0.03)), Paint()..color = a(Colors.black54))
        ..drawPath(cone, fill(const [Color(0xFF6A4A3A), Color(0xFF2A1A12)], box))
        ..drawPath(cone, line(const Color(0xFFB07A50), s * 0.025));
      final lava = Path()
        ..moveTo(at.dx - s * 0.1, at.dy - s * 0.2)
        ..lineTo(at.dx - s * 0.04, at.dy + s * 0.02)
        ..lineTo(at.dx + s * 0.02, at.dy - s * 0.08)
        ..lineTo(at.dx + s * 0.06, at.dy + s * 0.1)
        ..lineTo(at.dx + s * 0.1, at.dy - s * 0.2)
        ..close();
      c.drawPath(lava, fill(const [Color(0xFFFFE08A), Color(0xFFFF5A1F)], box));
      // the plume, bent towards its new home
      for (final (dx, dy, r) in [(0.02, -0.3, 0.08), (0.14, -0.38, 0.09), (0.28, -0.4, 0.07)]) {
        c.drawCircle(at + Offset(s * dx, s * dy), s * r, Paint()..color = a(const Color(0xFF5A4A44)));
      }
      c.drawPath(
        Path()
          ..moveTo(at.dx - s * 0.46, at.dy + s * 0.38)
          ..lineTo(at.dx - s * 0.2, at.dy + s * 0.34)
          ..lineTo(at.dx - s * 0.08, at.dy + s * 0.42)
          ..lineTo(at.dx + s * 0.1, at.dy + s * 0.35)
          ..lineTo(at.dx + s * 0.22, at.dy + s * 0.43)
          ..lineTo(at.dx + s * 0.46, at.dy + s * 0.37),
        line(const Color(0xFFFF7A3A), s * 0.035),
      );
    case DevCard.tideTurner:
      // a golden sun rising behind a curling wave
      c.drawCircle(at + Offset(0, -s * 0.06), s * 0.24, Paint()..color = a(const Color(0xFFFFD36A)));
      c.drawCircle(at + Offset(0, -s * 0.06), s * 0.24, line(const Color(0xFFFFF1C0), s * 0.02));
      final wave = Path()
        ..moveTo(at.dx - s * 0.46, at.dy + s * 0.4)
        ..lineTo(at.dx - s * 0.46, at.dy + s * 0.14)
        ..quadraticBezierTo(at.dx - s * 0.3, at.dy - s * 0.04, at.dx - s * 0.06, at.dy + s * 0.02)
        ..quadraticBezierTo(at.dx + s * 0.2, at.dy + s * 0.08, at.dx + s * 0.16, at.dy - s * 0.12)
        ..quadraticBezierTo(at.dx + s * 0.36, at.dy - s * 0.04, at.dx + s * 0.46, at.dy + s * 0.16)
        ..lineTo(at.dx + s * 0.46, at.dy + s * 0.4)
        ..close();
      c
        ..drawPath(wave, fill(const [Color(0xFF3FB8D0), Color(0xFF0E3C58)], box))
        ..drawPath(wave, line(const Color(0xFFDDF6FF), s * 0.03));
      for (var i = 0; i < 4; i++) {
        final p = Offset(at.dx - s * 0.3 + i * s * 0.18, at.dy + s * 0.22 + (i.isEven ? 0 : s * 0.06));
        c.drawCircle(p, s * 0.03, Paint()..color = a(const Color(0xFFFFE08A)));
      }
    case DevCard.stormHarvest:
      // a lightning bolt behind a bound sheaf of wheat
      c.drawPath(
        Path()
          ..moveTo(at.dx + s * 0.22, at.dy - s * 0.44)
          ..lineTo(at.dx + s * 0.04, at.dy - s * 0.08)
          ..lineTo(at.dx + s * 0.2, at.dy - s * 0.08)
          ..lineTo(at.dx + s * 0.0, at.dy + s * 0.3),
        line(const Color(0xFFFFF4C8), s * 0.05),
      );
      for (var i = -3; i <= 3; i++) {
        final top = at + Offset(i * s * 0.07, -s * 0.3 + i.abs() * s * 0.03);
        final foot = at + Offset(i * s * 0.035, s * 0.4);
        c.drawLine(foot, top, line(const Color(0xFFC9A040), s * 0.025));
        c.drawOval(
          Rect.fromCenter(center: top, width: s * 0.07, height: s * 0.16),
          Paint()..color = a(const Color(0xFFF2CF5A)),
        );
      }
      c.drawLine(
        at + Offset(-s * 0.14, s * 0.12),
        at + Offset(s * 0.14, s * 0.12),
        line(const Color(0xFF7A4E20), s * 0.06),
      );
    case DevCard.riseFromAsh:
      // a flame rising from a heap of ash, an Inn's roof in its heart
      c.drawOval(
        Rect.fromCenter(center: at + Offset(0, s * 0.36), width: s * 0.8, height: s * 0.16),
        Paint()..color = a(const Color(0xFF4A4440)),
      );
      final flame = Path()
        ..moveTo(at.dx, at.dy - s * 0.46)
        ..quadraticBezierTo(at.dx + s * 0.4, at.dy - s * 0.1, at.dx + s * 0.26, at.dy + s * 0.34)
        ..lineTo(at.dx - s * 0.26, at.dy + s * 0.34)
        ..quadraticBezierTo(at.dx - s * 0.4, at.dy - s * 0.1, at.dx, at.dy - s * 0.46)
        ..close();
      c
        ..drawPath(flame, fill(const [Color(0xFFFFF0A0), Color(0xFFFF9A3A), Color(0xFFB8361A)], box))
        ..drawPath(flame, line(const Color(0xFFFFE6B0), s * 0.02));
      final inn = Path()
        ..moveTo(at.dx - s * 0.16, at.dy + s * 0.3)
        ..lineTo(at.dx - s * 0.16, at.dy + s * 0.08)
        ..lineTo(at.dx, at.dy - s * 0.08)
        ..lineTo(at.dx + s * 0.16, at.dy + s * 0.08)
        ..lineTo(at.dx + s * 0.16, at.dy + s * 0.3)
        ..close();
      c
        ..drawPath(inn, Paint()..color = a(const Color(0xFF3A1E10)))
        ..drawRect(
          Rect.fromCenter(center: at + Offset(0, s * 0.22), width: s * 0.08, height: s * 0.14),
          Paint()..color = a(const Color(0xFFFFD36A)),
        );
    case DevCard.secretPassage:
      // a passage running under a rival's house: the house above, a lit tunnel below
      final house = Path()
        ..moveTo(at.dx - s * 0.2, at.dy - s * 0.06)
        ..lineTo(at.dx - s * 0.2, at.dy - s * 0.24)
        ..lineTo(at.dx, at.dy - s * 0.4)
        ..lineTo(at.dx + s * 0.2, at.dy - s * 0.24)
        ..lineTo(at.dx + s * 0.2, at.dy - s * 0.06)
        ..close();
      c
        ..drawPath(house, fill(const [Color(0xFF8A7A9A), Color(0xFF3A3248)], box))
        ..drawPath(house, line(const Color(0xFFD8D0F0), s * 0.02))
        ..drawLine(
          at + Offset(-s * 0.46, -s * 0.04),
          at + Offset(s * 0.46, -s * 0.04),
          line(const Color(0xFF6A5A40), s * 0.03),
        );
      final tunnel = RRect.fromRectAndRadius(
        Rect.fromCenter(center: at + Offset(0, s * 0.2), width: s * 0.86, height: s * 0.2),
        Radius.circular(s * 0.1),
      );
      c
        ..drawRRect(tunnel, Paint()..color = a(const Color(0xFF140E1E)))
        ..drawRRect(tunnel, line(const Color(0xFF9C8CF0), s * 0.025));
      for (var i = 0; i < 5; i++) {
        c.drawLine(
          at + Offset(-s * 0.34 + i * s * 0.17, s * 0.2),
          at + Offset(-s * 0.26 + i * s * 0.17, s * 0.2),
          line(const Color(0xFFE6D8FF), s * 0.035),
        );
      }
      c.drawCircle(at + Offset(s * 0.34, s * 0.2), s * 0.04, Paint()..color = a(const Color(0xFFFFD36A)));
    case DevCard.hiddenCove:
      // a sheltered bay between two cliffs, a small sail at anchor
      final water = Rect.fromCenter(center: at + Offset(0, s * 0.22), width: s * 0.9, height: s * 0.36);
      c.drawOval(water, fill(const [Color(0xFF2E8AC0), Color(0xFF0C2E48)], water));
      for (final side in [-1.0, 1.0]) {
        final cliff = Path()
          ..moveTo(at.dx + side * s * 0.46, at.dy + s * 0.4)
          ..lineTo(at.dx + side * s * 0.46, at.dy - s * 0.2)
          ..quadraticBezierTo(at.dx + side * s * 0.3, at.dy - s * 0.3, at.dx + side * s * 0.18, at.dy + s * 0.06)
          ..lineTo(at.dx + side * s * 0.24, at.dy + s * 0.4)
          ..close();
        c.drawPath(cliff, fill(const [Color(0xFF6A7A5A), Color(0xFF2A2E22)], box));
      }
      final mast = at + Offset(0, s * 0.18);
      c
        ..drawLine(mast, mast + Offset(0, -s * 0.36), line(const Color(0xFF5A3A1E), s * 0.025))
        ..drawPath(
          Path()
            ..moveTo(mast.dx + s * 0.01, mast.dy - s * 0.34)
            ..lineTo(mast.dx + s * 0.16, mast.dy - s * 0.06)
            ..lineTo(mast.dx + s * 0.01, mast.dy - s * 0.06)
            ..close(),
          Paint()..color = a(const Color(0xFFF4ECD8)),
        )
        ..drawPath(
          Path()
            ..moveTo(mast.dx - s * 0.14, mast.dy - s * 0.02)
            ..lineTo(mast.dx + s * 0.14, mast.dy - s * 0.02)
            ..lineTo(mast.dx + s * 0.1, mast.dy + s * 0.04)
            ..lineTo(mast.dx - s * 0.1, mast.dy + s * 0.04)
            ..close(),
          Paint()..color = a(const Color(0xFF6A4320)),
        );
  }
}
