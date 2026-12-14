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
  const StormBackdrop({super.key, this.animation, this.islandRight = false});

  /// Drive it from an existing loop; otherwise it runs its own.
  final Animation<double>? animation;

  /// On a wide screen, draw the title art smaller with its island in the right half of the
  /// screen (beside a headline on the left), its edges melting into the dark.
  final bool islandRight;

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
          LayoutBuilder(
            builder: (context, box) {
              final art = Image.asset(
                'assets/isles/board/title.webp',
                fit: BoxFit.cover,
                alignment: const Alignment(0, 0.3),
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox(),
              );
              final size = box.biggest;
              if (!widget.islandRight || size.width < 900) return art;
              // the island sits at about (0.49, 0.70) of the picture and spans 0.7 of its width
              final w = math.min(size.width * 0.6, size.height * 1.4);
              final h = w * 1080 / 1920;
              final at = Offset(size.width * 0.7 - w * 0.49, size.height * 0.56 - h * 0.70);
              Widget fade(Widget child, Alignment from, Alignment to, List<double> stops) => ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => LinearGradient(
                  begin: from,
                  end: to,
                  colors: const [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
                  stops: stops,
                ).createShader(r),
                child: child,
              );
              return Stack(
                children: [
                  Positioned.fromRect(
                    rect: Rect.fromLTWH(
                      at.dx.roundToDouble(),
                      at.dy.roundToDouble(),
                      w.roundToDouble(),
                      h.roundToDouble(),
                    ),
                    child: fade(
                      fade(art, Alignment.centerLeft, Alignment.centerRight, const [0, 0.2, 0.64, 0.9]),
                      Alignment.topCenter,
                      Alignment.bottomCenter,
                      const [0, 0.4, 0.74, 0.93],
                    ),
                  ),
                ],
              );
            },
          ),
          // darker at the top and bottom, and a little everywhere, so the menus read over it
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: widget.islandRight
                    ? const [Color(0x9904070A), Color(0x3304070A), Color(0x4404070A), Color(0xE604070A)]
                    : const [Color(0xD904070A), Color(0xA604070A), Color(0xB804070A), Color(0xF204070A)],
                stops: const [0, 0.35, 0.65, 1],
              ),
            ),
          ),
          if (!widget.islandRight)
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

/// Behind a match: a rendered dusk over the open sea, and far off a volcano smouldering under
/// its plume (tools/art/scenery.py). Over the picture only the crater lives: its glow breathes
/// and now and then it spits a few sparks. No rain: the island must read clearly.
class MatchBackdrop extends StatefulWidget {
  const MatchBackdrop({super.key});

  /// Where the crater is on the picture, 0..1 across and down (printed by scenery.py).
  static const crater = Offset(0.1235, 0.2327);
  static const picture = Size(1920, 1080);

  /// How the picture is laid over a [box]: covering it, the volcano kept in view on tall screens.
  static Alignment alignFor(Size box) => box.width >= box.height ? Alignment.center : const Alignment(-0.82, 0);

  /// Where the sea meets the sky on the picture, 0..1 down.
  static const horizon = 0.286;

  /// How far down a [box] the horizon lies, the picture covering the box.
  static double horizonIn(Size box) {
    final k = math.max(box.width / picture.width, box.height / picture.height);
    final dy = (box.height - picture.height * k) * (alignFor(box).y + 1) / 2;
    return dy + horizon * picture.height * k;
  }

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
    return LayoutBuilder(
      builder: (context, box) {
        final align = MatchBackdrop.alignFor(box.biggest);
        return Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF05080C)),
            Image.asset(
              'assets/isles/board/scenery.webp',
              fit: BoxFit.cover,
              alignment: align,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => const SizedBox(),
            ),
            RepaintBoundary(
              child: CustomPaint(painter: _CraterPainter(calm ? const AlwaysStoppedAnimation(0.5) : _t, align)),
            ),
          ],
        );
      },
    );
  }
}

const _eruptionLoop = Duration(seconds: 9);

/// The crater's breathing glow and its sparks, over the picture.
class _CraterPainter extends CustomPainter {
  _CraterPainter(this.t, this.align) : super(repaint: t);
  final Animation<double> t;
  final Alignment align;

  static double _hash(int i) {
    final x = math.sin(i * 12.9898 + 4.1) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas c, Size size) {
    const pic = MatchBackdrop.picture;
    final k = math.max(size.width / pic.width, size.height / pic.height);
    final dx = (size.width - pic.width * k) * (align.x + 1) / 2;
    final dy = (size.height - pic.height * k) * (align.y + 1) / 2;
    final at = Offset(dx + MatchBackdrop.crater.dx * pic.width * k, dy + MatchBackdrop.crater.dy * pic.height * k);
    final v = t.value;
    final unit = pic.width * k / 100; // a hundredth of the picture's width
    final breath = 0.6 + 0.25 * math.sin(v * math.pi * 2 * 3) + 0.15 * math.sin(v * math.pi * 2 * 7.3);
    final r = unit * 4.5;
    c.drawCircle(
      at,
      r,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF7A2A).withValues(alpha: 0.28 * breath),
            const Color(0x00FF4A10),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );
    // a burst of sparks early in each loop: thrown up, falling back
    for (var i = 0; i < 14; i++) {
      final launch = _hash(i + 40) * 0.12;
      final s = (v - launch) / 0.16;
      if (s <= 0 || s >= 1) continue;
      final dir = (_hash(i + 60) - 0.5) * 1.4;
      final up = unit * (3 + 4 * _hash(i + 80));
      final p = at + Offset(dir * unit * 3 * s, -up * 4 * s * (1 - s));
      c.drawCircle(
        p,
        math.max(1.0, unit * 0.12),
        Paint()
          ..color = Color.lerp(const Color(0xFFFFE6A0), const Color(0xFFE0401A), s)!.withValues(alpha: 1 - s * 0.6),
      );
    }
  }

  @override
  bool shouldRepaint(_CraterPainter old) => old.t != t || old.align != align;
}
