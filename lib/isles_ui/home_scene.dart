/// The landing page's scene: the 3D board's island seen low over the night sea from the south
/// (tools/art/board3d/home_shot.mjs), in the middle of the screen under the storm. The menus
/// float over it.
///
/// [launch] runs 0 to 1 when a match starts: the camera dives slowly into the island and the
/// light goes as it nears the tiles; the table then fades in out of the dark, where the 3D
/// board's own camera rises from the same low view to the table's.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fx.dart' show MatchBackdrop;

class HomeScene extends StatelessWidget {
  const HomeScene({super.key, required this.drift, required this.launch});

  /// A slow loop (the storm's): the camera breathes with it while the page waits.
  final Animation<double> drift;

  /// 0 at rest, 1 once the camera has dived into the island.
  final Animation<double> launch;

  static const picture = Size(3200, 1800);

  /// Where the island stands on the picture, as fractions of it: its centre, and its width
  /// (piers included) and height.
  static const island = Offset(0.5, 0.593);
  static const islandSize = Size(0.70, 0.47);

  /// How much closer the camera is at the end of the dive.
  static const dive = 2.3;

  /// How big the picture is drawn in [box]: covering it, unless the island would then be wider
  /// than the screen (a phone held upright) or too tall to leave room for the menus.
  static double scaleIn(Size box) {
    final cover = math.max(box.width / picture.width, box.height / picture.height);
    final wide = box.width >= 900;
    final byWidth = box.width * (wide ? 0.8 : 1.12) / (islandSize.width * picture.width);
    final byHeight = box.height * 0.5 / (islandSize.height * picture.height);
    return math.min(cover, math.min(byWidth, byHeight));
  }

  /// Where the island's centre goes in [box]: about the middle, between the title and the menus.
  static Offset islandAt(Size box) => Offset(box.width / 2, box.height * (box.width >= 900 ? 0.52 : 0.5));

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final k = scaleIn(size);
        final w = picture.width * k, h = picture.height * k;
        final focus = islandAt(size);
        // the picture's top-left, with the island on its spot. Where the picture covers the box it
        // never leaves a gap; where it can't, its edges melt into the night haze.
        var left = focus.dx - island.dx * w, top = focus.dy - island.dy * h;
        if (w >= size.width) left = left.clamp(size.width - w, 0.0);
        if (h >= size.height) top = top.clamp(size.height - h, 0.0);
        final at = Offset(left + island.dx * w, top + island.dy * h);
        Widget pic = Image.asset(
          'assets/isles/board/home_island.webp',
          fit: BoxFit.fill,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox(),
        );
        if (top > 0.5 || top + h < size.height - 0.5) pic = _fade(pic, Axis.vertical);
        if (left > 0.5 || left + w < size.width - 0.5) pic = _fade(pic, Axis.horizontal);
        final scene = Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: w,
              height: h,
              child: RepaintBoundary(child: pic),
            ),
          ],
        );
        return ColoredBox(
          color: MatchBackdrop.haze,
          // the camera settles in from a little closer when the page opens
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: calm ? 0 : 1, end: 0),
            duration: const Duration(milliseconds: 2600),
            curve: Curves.easeOutCubic,
            builder: (context, intro, _) => AnimatedBuilder(
              animation: Listenable.merge([drift, launch]),
              builder: (context, _) {
                final d = Curves.easeInOutCubic.transform(launch.value);
                final a = drift.value * math.pi * 2;
                final idle = calm ? 0.0 : 1 - d;
                // breathes, then dives, drawing the island's centre to the screen's
                final zoom = 1 + 0.05 * intro + 0.015 * idle * (1 + math.sin(a)) + (dive - 1) * d;
                final sway = Offset(math.cos(a) * 8, math.sin(a * 2) * 3) * idle;
                final pull = (size.center(Offset.zero) - at) * d;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform(
                      transform: Matrix4.identity()
                        ..translateByDouble(at.dx + sway.dx + pull.dx, at.dy + sway.dy + pull.dy, 0, 1)
                        ..scaleByDouble(zoom, zoom, 1, 1)
                        ..translateByDouble(-at.dx, -at.dy, 0, 1),
                      child: scene,
                    ),
                    // the last of the dive goes dark: the table fades in out of it
                    if (launch.value > 0.55)
                      IgnorePointer(
                        child: ColoredBox(
                          color: MatchBackdrop.haze.withValues(
                            alpha: 0.94 * Curves.easeIn.transform(((launch.value - 0.55) / 0.45).clamp(0.0, 1.0)),
                          ),
                        ),
                      ),
                    // a soft dark edge round the scene, deepening as the camera dives in
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            radius: 1.1 - 0.25 * d,
                            colors: [
                              const Color(0x0004070A),
                              Color.lerp(const Color(0x8804070A), const Color(0xEE04070A), d)!,
                            ],
                            stops: const [0.55, 1],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// [child] fading out at both ends along [axis].
  static Widget _fade(Widget child, Axis axis) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => LinearGradient(
      begin: axis == Axis.vertical ? Alignment.topCenter : Alignment.centerLeft,
      end: axis == Axis.vertical ? Alignment.bottomCenter : Alignment.centerRight,
      colors: const [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
      stops: const [0, 0.14, 0.86, 1],
    ).createShader(r),
    child: child,
  );
}
