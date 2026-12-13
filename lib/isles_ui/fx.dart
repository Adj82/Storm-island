/// Shared look for the game's menus, in the board's dark medieval style: stone panels edged in
/// bronze, forged buttons, and the island under its storm behind every menu, with rain, mist
/// and distant lightning moving over it.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'look.dart';

/// A dark stone panel edged in bronze. [accent] tints its edge and gives it a faint glow.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding, this.margin, this.accent});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final edge = accent ?? Look.bronze;
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xEE1C1713), Color(0xF2100D0A)],
        ),
        border: Border.all(color: edge.withValues(alpha: accent == null ? 0.16 : 0.32)),
        boxShadow: [
          const BoxShadow(color: Colors.black87, blurRadius: 30, offset: Offset(0, 10)),
          if (accent != null) BoxShadow(color: edge.withValues(alpha: 0.10), blurRadius: 36),
        ],
      ),
      child: child,
    );
  }
}

/// What a [ForgeButton] is made of: bronze for the main way on, ember for what is urgent,
/// iron for the quieter choices.
enum Metal { bronze, ember, iron }

/// A forged button, lettered in Cinzel, that warms on hover.
class ForgeButton extends StatefulWidget {
  const ForgeButton({
    super.key,
    required this.label,
    required this.icon,
    this.metal = Metal.bronze,
    this.onTap,
    this.big = false,
  });

  final String label;
  final IconData icon;
  final Metal metal;
  final VoidCallback? onTap;
  final bool big;

  @override
  State<ForgeButton> createState() => _ForgeButtonState();
}

class _ForgeButtonState extends State<ForgeButton> {
  bool hover = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    final (List<Color> faces, Color ink, Color glow) = switch (on ? widget.metal : null) {
      Metal.bronze => (
        const [Color(0xFFE2B76A), Color(0xFFC8963E), Color(0xFF8C652B)],
        const Color(0xFF1A130A),
        Look.bronze,
      ),
      Metal.ember => (
        const [Color(0xFFFFB866), Color(0xFFE47A2C), Color(0xFF9C4418)],
        const Color(0xFF1C0E05),
        Look.ember,
      ),
      Metal.iron => (const [Color(0xFF3B342C), Color(0xFF2A241E), Color(0xFF1C1814)], Look.parchment, Look.bronze),
      null => (const [Color(0xFF2A2621), Color(0xFF1E1B17), Color(0xFF171411)], Colors.white38, Colors.transparent),
    };
    final iron = on && widget.metal == Metal.iron;
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: AnimatedScale(
        scale: hover && on ? 1.03 : 1,
        duration: const Duration(milliseconds: 160),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: faces),
            border: Border.all(
              color: iron ? Look.bronze.withValues(alpha: hover ? 0.9 : 0.55) : Colors.black.withValues(alpha: 0.5),
            ),
            boxShadow: [
              const BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
              if (on)
                BoxShadow(
                  color: glow.withValues(alpha: hover ? 0.45 : 0.16),
                  blurRadius: hover ? 26 : 14,
                ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: widget.big ? 28 : 20, vertical: widget.big ? 17 : 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(widget.icon, color: ink, size: widget.big ? 22 : 19),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          color: ink,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          fontSize: widget.big ? 17 : 14.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades and lifts its child in, one beat after the one before it.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.order, required this.child});

  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 500 + order * 120),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}

/// Small capitals behind a short bronze rule, above a section.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 28,
        height: 2,
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Look.bronzeDark, Look.bronze])),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(text, overflow: TextOverflow.ellipsis, style: Look.label),
      ),
    ],
  );
}

/// Behind every menu: the island under its storm (the title art), darkened so text reads over
/// it, with rain, drifting mist and lightning far out at sea.
class StormBackdrop extends StatefulWidget {
  const StormBackdrop({super.key, this.animation});

  /// Drive it from an existing loop; otherwise it runs its own.
  final Animation<double>? animation;

  @override
  State<StormBackdrop> createState() => _StormBackdropState();
}

class _StormBackdropState extends State<StormBackdrop> with SingleTickerProviderStateMixin {
  AnimationController? _own;

  Animation<double> get _t =>
      widget.animation ?? (_own ??= AnimationController(vsync: this, duration: _loop)..repeat());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return DecoratedBox(
      decoration: const BoxDecoration(color: Look.deepSea),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/isles/board/title.webp',
            fit: BoxFit.cover,
            alignment: const Alignment(0, 0.3),
            errorBuilder: (_, _, _) => const SizedBox(),
          ),
          // darker at the top and bottom, and a little everywhere, so the menus read over it
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xD904070A), Color(0xA604070A), Color(0xB804070A), Color(0xF204070A)],
                stops: [0, 0.35, 0.65, 1],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(radius: 1.1, colors: [Color(0x0004070A), Color(0xB304070A)], stops: [0.45, 1]),
            ),
          ),
          RepaintBoundary(child: CustomPaint(painter: _WeatherPainter(calm ? const AlwaysStoppedAnimation(0.3) : _t))),
        ],
      ),
    );
  }
}

const _loop = Duration(seconds: 14);

/// Rain slanting in the wind, mist drifting low, and two strikes of lightning a loop, far out.
class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.t) : super(repaint: t);

  final Animation<double> t;

  static double _hash(int i) {
    final x = math.sin(i * 12.9898) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    final a = v * math.pi * 2;
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;

    // Lightning out at sea: the clouds flare, then a thin bolt to the horizon.
    for (final at in const [0.21, 0.69]) {
      final d = v - at;
      if (d < 0 || d >= 0.04) continue;
      final fade = 1 - d / 0.04;
      final flicker = (d * 380).floor().isEven ? 1.0 : 0.5;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFFC9D8EA).withValues(alpha: 0.16 * fade * flicker),
              Colors.transparent,
            ],
            stops: const [0, 0.55],
          ).createShader(rect),
      );
      final seed = (at * 1000).round();
      var p = Offset(w * (0.12 + 0.76 * _hash(seed)), h * 0.04);
      final path = Path()..moveTo(p.dx, p.dy);
      const steps = 10;
      for (var i = 1; i <= steps; i++) {
        p = Offset(p.dx + (_hash(seed + i) - 0.5) * w * 0.035, h * (0.04 + 0.3 * i / steps));
        path.lineTo(p.dx, p.dy);
      }
      canvas
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..color = const Color(0xFFB8CCE6).withValues(alpha: 0.18 * fade)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        )
        ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = const Color(0xFFEFF4FA).withValues(alpha: 0.75 * fade * flicker),
        );
    }

    // Mist rolling slowly along the water.
    for (var i = 0; i < 4; i++) {
      final drift = (_hash(i + 20) + v * (0.25 + 0.1 * i)) % 1;
      final c = Offset(-w * 0.3 + drift * w * 1.6, h * (0.7 + 0.08 * i));
      final r = Size(w * (0.35 + 0.15 * _hash(i + 21)), h * 0.09);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: r.width, height: r.height),
        Paint()
          ..color = const Color(0xFF9AA8B4).withValues(alpha: 0.05 + 0.03 * math.sin(a + i))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.height * 0.6),
      );
    }

    // Rain, slanting in the wind.
    final rain = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    const drops = 130;
    for (var i = 0; i < drops; i++) {
      final speed = 3 + 3 * _hash(i + 7);
      final len = 12 + 20 * _hash(i + 11);
      final x0 = _hash(i) * (w + 200) - 100;
      final y = ((_hash(i + 3) + v * speed) % 1) * (h + len) - len;
      final x = x0 + y * 0.2;
      rain.color = const Color(0xFFC8D2DC).withValues(alpha: 0.05 + 0.09 * _hash(i + 5));
      canvas.drawLine(Offset(x, y), Offset(x + len * 0.2, y + len), rain);
    }
  }

  @override
  bool shouldRepaint(_WeatherPainter old) => old.t != t;
}

/// Behind a match: a night sky over the sea, and far off a volcano that smoulders and every
/// few seconds bursts, throwing lava into the dark. No rain: the island must read clearly.
class MatchBackdrop extends StatefulWidget {
  const MatchBackdrop({super.key});

  @override
  State<MatchBackdrop> createState() => _MatchBackdropState();
}

class _MatchBackdropState extends State<MatchBackdrop> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: _eruptionLoop)..repeat();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (calm) _t.stop();
    return RepaintBoundary(
      child: CustomPaint(painter: _VolcanoPainter(calm ? const AlwaysStoppedAnimation(0.5) : _t), size: Size.infinite),
    );
  }
}

const _eruptionLoop = Duration(seconds: 10);

class _VolcanoPainter extends CustomPainter {
  _VolcanoPainter(this.t) : super(repaint: t);
  final Animation<double> t;

  static double _hash(int i) {
    final x = math.sin(i * 12.9898 + 4.1) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas c, Size size) {
    final v = t.value;
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    // the burst: strong for the first part of each loop, a smoulder the rest of the time
    final burst = v < 0.3 ? math.sin(v / 0.3 * math.pi) : 0.0;
    final smoulder = 0.55 + 0.15 * math.sin(v * math.pi * 6);

    // sky: ember-lit near the volcano, deep sea blue below
    c.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1B0F0D), Color(0xFF101A22), Color(0xFF0A141B), Color(0xFF05090C)],
          stops: [0, 0.32, 0.6, 1],
        ).createShader(rect),
    );
    // on a wide screen the volcano stands to the left of the island, where the sky is open;
    // on a tall one it rises behind the island's top
    final wide = w > h * 1.2;
    final horizon = h * (wide ? 0.46 : 0.36);
    final peak = wide ? Offset(w * 0.11, h * 0.25) : Offset(w * 0.5, h * 0.12);
    final span = wide ? w * 0.13 : w * 0.3;
    final glowR = span * (1.2 + 0.3 * burst);
    final glowRect = Rect.fromCircle(center: peak, radius: glowR);
    c.drawCircle(
      peak,
      glowR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF6A1A).withValues(alpha: 0.18 * smoulder + 0.25 * burst),
            const Color(0xFF8A1A0A).withValues(alpha: 0.08 + 0.1 * burst),
            Colors.transparent,
          ],
          stops: const [0, 0.4, 1],
        ).createShader(glowRect),
    );

    // smoke climbing from the crater and leaning with the wind
    for (var i = 0; i < 14; i++) {
      final k = (v + i / 14) % 1;
      final at = peak + Offset(span * 0.4 * k * k + (_hash(i) - 0.5) * span * 0.13, -h * 0.02 - h * 0.2 * k);
      final r = span * (0.1 + 0.3 * k);
      final a = (1 - k) * (0.22 + 0.2 * burst);
      c.drawCircle(
        at,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFF4A3A34).withValues(alpha: a),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: at, radius: r)),
      );
    }

    // far ridges, then the cone
    final ridge = Path()..moveTo(0, horizon);
    for (var x = 0.0; x <= w; x += w / 24) {
      ridge.lineTo(
        x,
        horizon - h * 0.05 * (0.5 + 0.5 * math.sin(x / w * 9 + 1.3)) * (0.6 + 0.4 * _hash((x / w * 24).round())),
      );
    }
    ridge
      ..lineTo(w, horizon + h * 0.04)
      ..lineTo(0, horizon + h * 0.04)
      ..close();
    c.drawPath(ridge, Paint()..color = const Color(0xFF0C1014));
    final crater = span * 0.12;
    final cone = Path()
      ..moveTo(peak.dx - span, horizon + h * 0.02)
      ..quadraticBezierTo(peak.dx - span * 0.33, peak.dy + h * 0.12, peak.dx - crater, peak.dy)
      ..lineTo(peak.dx + crater, peak.dy)
      ..quadraticBezierTo(peak.dx + span * 0.33, peak.dy + h * 0.12, peak.dx + span, horizon + h * 0.02)
      ..close();
    c.drawPath(
      cone,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF241612), Color(0xFF0D0F12)],
        ).createShader(cone.getBounds()),
    );
    // lava running down the flanks, brighter in a burst
    final lava = Paint()
      ..color = const Color(0xFFFF5A14).withValues(alpha: 0.35 * smoulder + 0.5 * burst)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, w * 0.003)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    for (var i = 0; i < 4; i++) {
      final side = i.isEven ? -1 : 1;
      final p = Path()..moveTo(peak.dx + side * crater * 0.5, peak.dy + 2);
      final reach = 0.4 + 0.15 * i;
      for (var s = 1; s <= 8; s++) {
        final f = s / 8 * reach;
        p.lineTo(
          peak.dx + side * span * (0.07 + 0.53 * f) + math.sin(s * 1.7 + i) * span * 0.02,
          peak.dy + (horizon - peak.dy) * f,
        );
      }
      c.drawPath(p, lava);
    }
    // the crater's mouth
    c.drawOval(
      Rect.fromCenter(center: peak, width: crater * 2.4, height: crater * 0.7),
      Paint()
        ..color = const Color(0xFFFFB04A).withValues(alpha: 0.6 * smoulder + 0.4 * burst)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // lava bombs thrown up in the burst
    if (v < 0.42) {
      for (var i = 0; i < 26; i++) {
        final launch = _hash(i + 40) * 0.18;
        final k = (v - launch) / 0.24;
        if (k <= 0 || k >= 1) continue;
        final dir = (_hash(i + 60) - 0.5) * 1.6;
        final speed = h * (0.12 + 0.14 * _hash(i + 80));
        final p = peak + Offset(dir * span * 0.4 * k, -speed * 4 * k * (1 - k) * 1.2 + h * 0.05 * k * k);
        final hot = Color.lerp(const Color(0xFFFFF0B0), const Color(0xFFD8300A), k)!;
        c.drawCircle(
          p,
          math.max(1.5, w * 0.0035),
          Paint()
            ..color = hot.withValues(alpha: 1 - k * 0.5)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
        );
      }
    }

    // embers drifting up across the sky
    for (var i = 0; i < 30; i++) {
      final k = (v * (1 + _hash(i + 3)) + _hash(i)) % 1;
      final x = peak.dx + span * (_hash(i + 9) - 0.5) * 1.6 + math.sin(k * 6 + i) * span * 0.1 + k * span * 0.3;
      final y = horizon - k * h * 0.4;
      c.drawCircle(Offset(x, y), 1.4, Paint()..color = const Color(0xFFFF9A3C).withValues(alpha: (1 - k) * 0.55));
    }

    // the sea below the horizon, faintly lit by the fire
    final sea = Rect.fromLTRB(0, horizon + h * 0.02, w, h);
    c.drawRect(
      sea,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(const Color(0xFF13222C), const Color(0xFF3A1A10), 0.25 + 0.3 * burst)!,
            const Color(0xFF0A141B),
            const Color(0xFF05090C),
          ],
          stops: const [0, 0.4, 1],
        ).createShader(sea),
    );
  }

  @override
  bool shouldRepaint(_VolcanoPainter old) => old.t != t;
}
