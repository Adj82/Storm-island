/// The island seen low over the night sea from the south: a photograph of the 3D board
/// (tools/art/board3d/home_shot.mjs). The home page shows it in the middle of the screen, with
/// the menus over it, and dives into it when a match starts; the other menus show it darkened
/// behind them ([StormBackdrop]).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fx.dart' show MatchBackdrop;

/// The island's picture laid in its box at rest: its island centred a little above the middle,
/// its edges melting into the night haze where it doesn't reach the box's.
class IslandPicture extends StatelessWidget {
  const IslandPicture({super.key});

  static const asset = 'assets/isles/board/island.webp';
  static const picture = Size(3200, 1800);

  /// Where the island stands on the picture, as fractions of it: its centre, and its width
  /// (piers included) and height.
  static const island = Offset(0.5, 0.593);
  static const islandSize = Size(0.70, 0.47);

  /// How big the picture is drawn in [box]: covering it, unless the island would then be too
  /// wide (a phone held upright) or too tall to leave room for the title and the menus.
  static double scaleIn(Size box) {
    final cover = math.max(box.width / picture.width, box.height / picture.height);
    final wide = box.width >= 900;
    final byWidth = box.width * (wide ? 0.66 : 1.0) / (islandSize.width * picture.width);
    final byHeight = box.height * 0.42 / (islandSize.height * picture.height);
    return math.min(cover, math.min(byWidth, byHeight));
  }

  /// The picture's place in [box], and the island's centre on screen.
  static (Rect, Offset) placeIn(Size box) {
    final k = scaleIn(box);
    final w = picture.width * k, h = picture.height * k;
    final focus = Offset(box.width / 2, box.height * (box.width >= 900 ? 0.52 : 0.5));
    // where the picture covers the box it never leaves a gap
    var left = focus.dx - island.dx * w, top = focus.dy - island.dy * h;
    if (w >= box.width) left = left.clamp(box.width - w, 0.0);
    if (h >= box.height) top = top.clamp(box.height - h, 0.0);
    return (Rect.fromLTWH(left, top, w, h), Offset(left + island.dx * w, top + island.dy * h));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final (rect, _) = placeIn(size);
      Widget pic = Image.asset(
        asset,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const SizedBox(),
      );
      if (rect.top > 0.5 || rect.bottom < size.height - 0.5) pic = _fade(pic, Axis.vertical);
      if (rect.left > 0.5 || rect.right < size.width - 0.5) pic = _fade(pic, Axis.horizontal);
      return ColoredBox(
        color: MatchBackdrop.haze,
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: RepaintBoundary(child: pic),
            ),
          ],
        ),
      );
    },
  );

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

/// The home page's scene: the island, breathing slowly while the page waits.
///
/// [launch] runs 0 to 1 when a match starts: the camera dives slowly into the island and the
/// light goes as it nears the tiles; the next screen then fades in out of the dark (a match's 3D
/// board rises from the same low view to the table's).
class HomeScene extends StatelessWidget {
  const HomeScene({super.key, required this.drift, required this.launch});

  /// A slow loop (the storm's): the camera breathes with it.
  final Animation<double> drift;

  /// 0 at rest, 1 once the camera has dived into the island.
  final Animation<double> launch;

  /// How much closer the camera is at the end of the dive.
  static const dive = 2.8;

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final (_, at) = IslandPicture.placeIn(size);
        const scene = IslandPicture();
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
                    // the last of the dive goes dark: the next screen fades in out of it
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
}
