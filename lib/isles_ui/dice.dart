/// Two bone dice that tumble when a new roll comes in, then settle on it.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'look.dart';

class RollingDice extends StatefulWidget {
  const RollingDice(this.a, this.b, {super.key, this.size = 32});
  final int a, b;
  final double size;

  @override
  State<RollingDice> createState() => _RollingDiceState();
}

class _RollingDiceState extends State<RollingDice> with SingleTickerProviderStateMixin {
  late final _roll = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  final _rnd = math.Random();

  @override
  void initState() {
    super.initState();
    _roll.forward(from: 0);
  }

  @override
  void didUpdateWidget(RollingDice old) {
    super.didUpdateWidget(old);
    if (old.a != widget.a || old.b != widget.b) _roll.forward(from: 0);
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _roll,
      builder: (context, _) {
        final t = calm ? 1.0 : _roll.value;
        Widget die(int value, int i) {
          // tumbling: random faces, spinning, dropping in with a bounce
          final settle = Curves.easeOutBack.transform(t);
          final face = t < 0.7 ? _rnd.nextInt(6) + 1 : value;
          final spin = (1 - settle) * (i == 0 ? 2.4 : -2.9);
          final drop = (1 - Curves.bounceOut.transform(t)) * -widget.size * 0.6;
          return Transform.translate(
            offset: Offset(0, drop),
            child: Transform.rotate(
              angle: spin,
              child: Padding(
                padding: const EdgeInsets.only(left: 5),
                child: CustomPaint(size: Size.square(widget.size), painter: _DieFace(face)),
              ),
            ),
          );
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            die(widget.a, 0),
            die(widget.b, 1),
            Opacity(
              opacity: ((t - 0.6) / 0.4).clamp(0.0, 1.0),
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '${widget.a + widget.b}',
                  style: TextStyle(
                    fontFamily: 'Cinzel',
                    fontWeight: FontWeight.w800,
                    fontSize: widget.size * 0.72,
                    color: widget.a + widget.b == 7 ? Look.ember : Look.parchment,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A die face: old bone, worn at the edges, with drilled pips.
class _DieFace extends CustomPainter {
  _DieFace(this.value);
  final int value;

  static const _pips = {
    1: [(0.5, 0.5)],
    2: [(0.27, 0.27), (0.73, 0.73)],
    3: [(0.27, 0.27), (0.5, 0.5), (0.73, 0.73)],
    4: [(0.27, 0.27), (0.73, 0.27), (0.27, 0.73), (0.73, 0.73)],
    5: [(0.27, 0.27), (0.73, 0.27), (0.5, 0.5), (0.27, 0.73), (0.73, 0.73)],
    6: [(0.27, 0.25), (0.73, 0.25), (0.27, 0.5), (0.73, 0.5), (0.27, 0.75), (0.73, 0.75)],
  };

  @override
  void paint(Canvas c, Size size) {
    final s = size.width;
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.2));
    c
      ..drawRRect(
        r.shift(Offset(0, s * 0.06)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.55)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.06),
      )
      ..drawRRect(
        r,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF2E8D2), Color(0xFFD9C8A4), Color(0xFFB59C72)],
            stops: [0, 0.55, 1],
          ).createShader(Offset.zero & size),
      )
      ..drawRRect(
        r.deflate(s * 0.02),
        Paint()
          ..color = const Color(0xFF6B5638).withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.03,
      );
    for (final (x, y) in _pips[value]!) {
      final at = Offset(x * s, y * s);
      c
        ..drawCircle(
          at + Offset(0, s * 0.012),
          s * 0.085,
          Paint()..color = const Color(0xFFFFF6E0).withValues(alpha: 0.6),
        )
        ..drawCircle(at, s * 0.08, Paint()..color = const Color(0xFF241A10));
    }
  }

  @override
  bool shouldRepaint(_DieFace old) => old.value != value;
}
