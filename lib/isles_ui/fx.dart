/// Shared look for the game's menus, in the board's dark medieval style: stone panels edged in
/// bronze, forged buttons, and the island under its storm behind every menu, with rain, mist
/// and distant lightning moving over it.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'island_scene.dart';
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
    final short = isShortScreen(context);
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
                padding: short
                    ? EdgeInsets.symmetric(horizontal: widget.big ? 20 : 14, vertical: widget.big ? 11 : 9)
                    : EdgeInsets.symmetric(horizontal: widget.big ? 28 : 20, vertical: widget.big ? 17 : 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(widget.icon, color: ink, size: widget.big ? 22 : 19),
                    SizedBox(width: short ? 8 : 10),
                    Flexible(
                      child: Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          color: ink,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          fontSize: widget.big ? (short ? 15.5 : 17) : (short ? 13.5 : 14.5),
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

/// A looping 0..1 animation for the slow backdrops behind menus, moved [fps] times a second by a
/// timer instead of at every refresh of the screen. On the web every frame redraws the whole
/// page, so a backdrop on the screen's refresh rate kept a laptop's graphics chip busy just to
/// show a menu (measured: about 8 W more than a still page); rain and drifting mist look the same
/// at 30. Like a ticker it rests while its page is out of sight: [attach] it from
/// didChangeDependencies.
class SlowLoop extends Animation<double>
    with AnimationLocalListenersMixin, AnimationLocalStatusListenersMixin, AnimationEagerListenerMixin {
  SlowLoop({required this.period, this.fps = 30});

  final Duration period;
  final int fps;
  final _clock = Stopwatch();
  Timer? _timer;
  ValueListenable<TickerModeData>? _on;
  double _value = 0;

  @override
  double get value => _value;

  @override
  AnimationStatus get status => AnimationStatus.forward;

  /// Runs while [context]'s page is in sight (its [TickerMode]).
  void attach(BuildContext context) {
    final on = TickerMode.getValuesNotifier(context);
    if (identical(on, _on)) return;
    _on?.removeListener(_sync);
    _on = on..addListener(_sync);
    _sync();
  }

  void _sync() {
    final run = _on?.value.enabled ?? true;
    if (run && _timer == null) {
      _clock.start();
      _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) {
        _value = (_clock.elapsedMicroseconds / period.inMicroseconds) % 1;
        notifyListeners();
      });
    } else if (!run && _timer != null) {
      _timer!.cancel();
      _timer = null;
      _clock.stop();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _on?.removeListener(_sync);
    clearListeners();
    clearStatusListeners();
    super.dispose();
  }
}

/// Behind every menu: the island low over the night sea ([IslandPicture], as on the home page),
/// darkened so text reads over it, with rain, drifting mist and lightning far out at sea.
class StormBackdrop extends StatefulWidget {
  const StormBackdrop({super.key, this.animation});

  /// Drive it from an existing loop; otherwise it runs its own.
  final Animation<double>? animation;

  @override
  State<StormBackdrop> createState() => _StormBackdropState();
}

class _StormBackdropState extends State<StormBackdrop> {
  SlowLoop? _own;

  Animation<double> get _t => widget.animation ?? (_own ??= SlowLoop(period: _loop));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animation == null) (_own ??= SlowLoop(period: _loop)).attach(context);
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: Look.deepSea),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const IslandPicture(),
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
          StormWeather(animation: _t),
        ],
      ),
    );
  }
}

/// Rain, mist and far lightning over whatever is behind it, on [animation]'s loop.
class StormWeather extends StatelessWidget {
  const StormWeather({super.key, required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _WeatherPainter(calm ? const AlwaysStoppedAnimation(0.3) : animation),
        ),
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

/// Behind a match: the 3D board's night sea, its haze and the far islands, seen from low over
/// the water (tools/art/board3d/shots_2d.mjs, tools/art/board2d_from_3d.py). Still: the island
/// must read clearly.
class MatchBackdrop extends StatelessWidget {
  const MatchBackdrop({super.key});

  static const picture = Size(1920, 1080);

  /// How the picture is laid over a [box]: covering it.
  static Alignment alignFor(Size box) => Alignment.center;

  /// Where the sea meets the sky on the picture, 0..1 down.
  static const horizon = 0.286;

  /// How far down a [box] the horizon lies, the picture covering the box.
  static double horizonIn(Size box) {
    final k = math.max(box.width / picture.width, box.height / picture.height);
    final dy = (box.height - picture.height * k) * (alignFor(box).y + 1) / 2;
    return dy + horizon * picture.height * k;
  }

  /// The night haze, where the picture runs out.
  static const haze = Color(0xFF070B12);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: haze),
        Image.asset(
          'assets/isles/board/scenery.webp',
          fit: BoxFit.cover,
          alignment: alignFor(box.biggest),
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox(),
        ),
      ],
    ),
  );
}
