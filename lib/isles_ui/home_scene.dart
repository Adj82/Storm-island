/// The landing page's scene: today's island, drawn with the match's own tiles and sea, in the
/// middle of the screen under the storm. The menus float over it.
///
/// [launch] runs 0 to 1 when a match starts: the camera dives slowly into the island (the sea
/// far off moves less than the island, so it feels deep) and the light goes as it nears the
/// tiles; the table then fades in out of the dark.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../isles/isles.dart';
import 'art.dart';
import 'board.dart';
import 'fx.dart';

class HomeScene extends StatelessWidget {
  const HomeScene({super.key, required this.game, required this.drift, required this.launch});

  /// The island shown: today's island, the one a solo match is played on.
  final Game game;

  /// A slow loop (the storm's): the camera breathes with it while the page waits.
  final Animation<double> drift;

  /// 0 at rest, 1 once the camera has dived into the island.
  final Animation<double> launch;

  /// How much closer the camera is at the end of the dive.
  static const dive = 2.3;

  /// The room the island leaves round it on the page: the title above, the ways to play below.
  static EdgeInsets islandInset(Size size) {
    final wide = size.width >= 900;
    return wide
        ? EdgeInsets.fromLTRB(size.width * 0.12, size.height * 0.23, size.width * 0.12, size.height * 0.15)
        : // on a phone the island is as wide as the screen allows: the harbours may touch its edges
          EdgeInsets.fromLTRB(-size.width * 0.06, size.height * 0.27, -size.width * 0.06, size.height * 0.25);
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final inset = islandInset(size);
        // the island's centre on screen: the camera dives towards it
        final focus = Offset((inset.left + size.width - inset.right) / 2, (inset.top + size.height - inset.bottom) / 2);
        final screenCentre = size.center(Offset.zero);
        const sea = MatchBackdrop();
        final island = IgnorePointer(
          child: ListenableBuilder(
            listenable: IslesArt.instance,
            // the flat board never shows here: the island fades in once its art has loaded
            builder: (context, child) => AnimatedOpacity(
              opacity: IslesArt.instance.ready ? 1 : 0,
              duration: const Duration(milliseconds: 1200),
              curve: Curves.easeOut,
              child: child,
            ),
            child: IslesBoard(game: game, version: 0, preview: true, inset: inset),
          ),
        );
        // the camera settles in from a little closer when the page opens
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: calm ? 0 : 1, end: 0),
          duration: const Duration(milliseconds: 2600),
          curve: Curves.easeOutCubic,
          builder: (context, intro, _) => AnimatedBuilder(
            animation: Listenable.merge([drift, launch]),
            builder: (context, _) {
              final d = Curves.easeInOutCubic.transform(launch.value);
              final a = drift.value * math.pi * 2;
              final idle = calm ? 0.0 : 1 - d;
              // the island: breathes, then dives, drawing its centre to the screen's
              final zoom = 1 + 0.06 * intro + 0.012 * idle * (1 + math.sin(a)) + (dive - 1) * d;
              final sway = Offset(math.cos(a) * 6, math.sin(a * 2) * 3) * idle;
              final pull = (screenCentre - focus) * d;
              // the sea far off: the same, much less
              final far = 1.04 + 0.03 * intro + 0.006 * idle * (1 + math.sin(a)) + 0.22 * d;
              return Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: MatchBackdrop.haze,
                    child: Transform.scale(scale: far, child: sea),
                  ),
                  Transform(
                    transform: Matrix4.identity()
                      ..translateByDouble(focus.dx + sway.dx + pull.dx, focus.dy + sway.dy + pull.dy, 0, 1)
                      ..scaleByDouble(zoom, zoom, 1, 1)
                      ..translateByDouble(-focus.dx, -focus.dy, 0, 1),
                    child: island,
                  ),
                  // the last of the dive goes dark: the table fades in out of it
                  if (launch.value > 0.55)
                    IgnorePointer(
                      child: ColoredBox(
                        color: MatchBackdrop.haze.withValues(
                          alpha: 0.92 * Curves.easeIn.transform(((launch.value - 0.55) / 0.45).clamp(0.0, 1.0)),
                        ),
                      ),
                    ),
                  // a soft dark edge round the scene, deepening as the camera dives in
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: 1.05 - 0.2 * d,
                          colors: [
                            const Color(0x0004070A),
                            Color.lerp(const Color(0x9904070A), const Color(0xEE04070A), d)!,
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
        );
      },
    );
  }
}
