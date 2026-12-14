/// The game's crest: a storm-struck volcano island inside a bronze compass ring. Painted, so
/// it stays sharp at any size; the same painter makes the app icons
/// (tools/shots/crest_icons_test.dart).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The crest at [size]. With [animation] the crater glows and the lightning flickers.
class StormCrest extends StatelessWidget {
  const StormCrest({super.key, this.size = 46, this.animation});
  final double size;
  final Animation<double>? animation;

  @override
  Widget build(BuildContext context) {
    final a = animation;
    Widget paint(double t) => CustomPaint(
      size: Size.square(size),
      painter: CrestPainter(t: t),
    );
    return RepaintBoundary(
      child: a == null ? paint(0.2) : AnimatedBuilder(animation: a, builder: (context, _) => paint(a.value)),
    );
  }
}

class CrestPainter extends CustomPainter {
  CrestPainter({this.t = 0.2, this.ring = true});

  /// Time, 0..1 looping: drives the glow and the flashes.
  final double t;

  /// Whether to draw the outer ring (off for the full-bleed maskable app icon).
  final bool ring;

  static const _bronze = Color(0xFFC8963E);
  static const _bronzeLight = Color(0xFFF0CF85);
  static const _bronzeDark = Color(0xFF5A4424);
  static const _ember = Color(0xFFFF9A3C);
  static const _parchment = Color(0xFFEDE3CB);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    canvas.scale(s / 100); // draw on a 100 x 100 grid
    const c = Offset(50, 50);

    // A slow pulse for the crater, and a short double flash of lightning three times a loop.
    final pulse = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 3);
    final phase = (t * 3) % 1.0;
    final flash = phase < 0.04 ? 1.0 : (phase > 0.07 && phase < 0.10 ? 0.7 : 0.0);

    final inner = ring ? 37.0 : 50.0;
    final disc = Path()..addOval(Rect.fromCircle(center: c, radius: inner));

    // ---- the outer ring: bronze, with compass points ---------------------------------------
    if (ring) {
      // the four compass points stick out of the ring
      final points = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_bronzeLight, _bronze, _bronzeDark],
        ).createShader(const Rect.fromLTWH(0, 0, 100, 100));
      for (var i = 0; i < 4; i++) {
        final ang = i * math.pi / 2 - math.pi / 2;
        final dir = Offset(math.cos(ang), math.sin(ang));
        final side = Offset(-dir.dy, dir.dx);
        final tip = c + dir * 49.5;
        final base = c + dir * 40;
        canvas.drawPath(
          Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo((base + side * 5.2).dx, (base + side * 5.2).dy)
            ..lineTo((base - side * 5.2).dx, (base - side * 5.2).dy)
            ..close(),
          points,
        );
      }
      // the ring itself
      canvas.drawCircle(c, 44, Paint()..color = Colors.black.withValues(alpha: 0.55));
      canvas.drawCircle(
        c,
        41.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..shader = const SweepGradient(
            colors: [_bronzeDark, _bronzeLight, _bronze, _bronzeDark, _bronze, _bronzeLight, _bronzeDark],
          ).createShader(Rect.fromCircle(center: c, radius: 44)),
      );
      // ticks round the ring, like a compass card
      final tick = Paint()
        ..color = _bronzeDark
        ..strokeWidth = 0.8;
      for (var i = 0; i < 32; i++) {
        if (i % 8 == 0) continue;
        final ang = i * math.pi / 16;
        final dir = Offset(math.cos(ang), math.sin(ang));
        canvas.drawLine(c + dir * 39.6, c + dir * (i.isEven ? 43.6 : 42.4), tick);
      }
      canvas.drawCircle(
        c,
        38.2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = _bronzeDark,
      );
    }

    canvas.save();
    canvas.clipPath(disc);

    // ---- sky: storm night, lit from the crater ------------------------------------------------
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(const Color(0xFF0C1620), const Color(0xFF3A4C66), flash * 0.6)!,
            const Color(0xFF1C2230),
            Color.lerp(const Color(0xFF3A2116), const Color(0xFF5A2A14), pulse * 0.6)!,
          ],
          stops: const [0.0, 0.5, 0.72],
        ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
    );
    // the crater's glow on the clouds
    canvas.drawCircle(
      const Offset(50, 52),
      30,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _ember.withValues(alpha: 0.35 + 0.2 * pulse),
            _ember.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: const Offset(50, 52), radius: 30)),
    );

    // ---- storm clouds across the top ---------------------------------------------------------
    final cloud = Paint()..color = Color.lerp(const Color(0xFF232B38), const Color(0xFF4A5A74), flash * 0.7)!;
    final cloudPath = Path()
      ..moveTo(0, 0)
      ..lineTo(100, 0)
      ..lineTo(100, 30)
      ..cubicTo(92, 34, 86, 27, 80, 31)
      ..cubicTo(74, 36, 66, 28, 60, 32)
      ..cubicTo(55, 35, 50, 29, 44, 31)
      ..cubicTo(37, 34, 31, 27, 24, 31)
      ..cubicTo(17, 35, 10, 28, 0, 32)
      ..close();
    canvas.drawPath(cloudPath, cloud);
    canvas.drawPath(
      Path()
        ..moveTo(0, 22)
        ..cubicTo(14, 19, 22, 25, 34, 21)
        ..cubicTo(46, 17, 56, 24, 68, 20)
        ..cubicTo(80, 16, 90, 22, 100, 19),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = _parchment.withValues(alpha: 0.10 + 0.25 * flash),
    );

    // ---- lightning: from the cloud down to the peak -------------------------------------------
    final bolt = Path()
      ..moveTo(63, 26)
      ..lineTo(56, 37)
      ..lineTo(60.5, 37.5)
      ..lineTo(52.5, 49)
      ..lineTo(55, 41.5)
      ..lineTo(50.5, 41)
      ..lineTo(57, 29.5)
      ..close();
    final boltGlow = 0.35 + 0.65 * flash;
    canvas.drawPath(
      bolt,
      Paint()
        ..color = _bronzeLight.withValues(alpha: 0.55 * boltGlow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawPath(bolt, Paint()..color = Color.lerp(_bronzeLight, Colors.white, flash)!);

    // ---- the volcano island ------------------------------------------------------------------
    final mountain = Path()
      ..moveTo(14, 72)
      ..cubicTo(22, 68, 30, 62, 37, 55)
      ..lineTo(44.5, 51.5)
      ..lineTo(55.5, 51.5)
      ..lineTo(63, 56)
      ..cubicTo(70, 62, 78, 68, 86, 72)
      ..close();
    canvas.drawPath(
      mountain,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3B2A20), Color(0xFF14100D)],
        ).createShader(const Rect.fromLTWH(14, 50, 72, 22)),
    );
    // a lit edge on the left slope, from the crater
    canvas.drawPath(
      Path()
        ..moveTo(44.5, 51.5)
        ..lineTo(37, 55)
        ..cubicTo(30, 62, 22, 68, 14, 72),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _ember.withValues(alpha: 0.35 + 0.25 * pulse),
    );
    // the crater and a lava run down the slope
    final hot = Color.lerp(const Color(0xFFE2541E), const Color(0xFFFFC266), pulse)!;
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 51.6), width: 13, height: 3.2),
      Paint()
        ..color = hot.withValues(alpha: 0.6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
    canvas.drawOval(Rect.fromCenter(center: const Offset(50, 51.6), width: 9, height: 1.8), Paint()..color = hot);
    for (final (path, w) in [
      (
        Path()
          ..moveTo(48.5, 52.4)
          ..cubicTo(47, 55.5, 44.5, 57, 43.5, 61),
        1.1,
      ),
    ]) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = w
          ..color = _ember.withValues(alpha: 0.8),
      );
    }
    // embers rising
    final sparks = Paint()..color = const Color(0xFFFFC266);
    for (var i = 0; i < 4; i++) {
      final k = (t * 2 + i / 4) % 1.0;
      canvas.drawCircle(Offset(50 + math.sin((k + i) * 7) * 3.5, 50 - k * 9), 0.7 * (1 - k), sparks);
    }

    // ---- the sea: two curling waves --------------------------------------------------------
    canvas.drawRect(
      const Rect.fromLTWH(0, 70, 100, 30),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF15303A), Color(0xFF081217)],
        ).createShader(const Rect.fromLTWH(0, 70, 100, 30)),
    );
    // the crater's light on the water
    canvas.drawPath(
      Path()
        ..moveTo(47, 71)
        ..lineTo(53, 71)
        ..lineTo(55, 77)
        ..lineTo(45, 77)
        ..close(),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _ember.withValues(alpha: 0.35 + 0.15 * pulse),
            _ember.withValues(alpha: 0),
          ],
        ).createShader(const Rect.fromLTWH(44, 71, 12, 6)),
    );
    // waves as rows of scalloped arcs, the old sea-wave pattern
    final fill = Paint()..color = const Color(0xFF0C1E26);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (final (row, y) in [(0, 80.0), (1, 87.0), (2, 94.0), (3, 101.0)]) {
      final shift = row.isOdd ? 6.0 : 0.0;
      for (var x = -12.0 + shift; x < 112; x += 12) {
        final at = Offset(x, y);
        canvas.drawCircle(at, 6, fill);
        for (final (r, alpha) in [(6.0, 0.9), (4.1, 0.55), (2.2, 0.35)]) {
          canvas.drawArc(
            Rect.fromCircle(center: at, radius: r),
            math.pi,
            math.pi,
            false,
            line..color = _parchment.withValues(alpha: alpha * (1 - row * 0.18)),
          );
        }
      }
    }

    canvas.restore();

    // a thin inner shadow so the scene sits inside the ring
    canvas.drawCircle(
      c,
      inner - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.black.withValues(alpha: 0.6),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(CrestPainter old) => old.t != t || old.ring != ring;
}
