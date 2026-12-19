import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/orientation.dart';
import 'fx.dart';
import 'look.dart';

/// Whether this is a phone (not a tablet or a computer), from its platform and its size.
bool isPhone(BuildContext context) {
  final phoneOs = switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };
  return phoneOs && MediaQuery.sizeOf(context).shortestSide < 600;
}

/// On a phone held upright, covers the app and asks the player to turn the phone sideways: the
/// island, the players and the moves are laid out for landscape. The app underneath keeps its
/// place, so turning back shows it just as it was.
class TurnSideways extends StatelessWidget {
  const TurnSideways({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final upright = isPhone(context) && size.height > size.width;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        if (upright) const Positioned.fill(child: _Prompt()),
      ],
    );
  }
}

class _Prompt extends StatefulWidget {
  const _Prompt();

  @override
  State<_Prompt> createState() => _PromptState();
}

class _PromptState extends State<_Prompt> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  bool _failed = false;

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  Future<void> _lock() async {
    final ok = await lockLandscape();
    if (!ok && mounted) setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Look.deepSea,
      child: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -0.2), radius: 1.1, colors: [Color(0xFF1C1712), Look.deepSea]),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _turn,
                builder: (_, child) {
                  // rest upright, turn a quarter, rest sideways, turn back
                  final t = _turn.value;
                  final k = t < 0.2
                      ? 0.0
                      : t < 0.45
                      ? Curves.easeInOutCubic.transform((t - 0.2) / 0.25)
                      : t < 0.75
                      ? 1.0
                      : 1 - Curves.easeInOutCubic.transform((t - 0.75) / 0.25);
                  return Transform.rotate(angle: -k * math.pi / 2, child: child);
                },
                child: Container(
                  width: 62,
                  height: 108,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Look.bronze, width: 3),
                    boxShadow: [BoxShadow(color: Look.bronze.withValues(alpha: 0.3), blurRadius: 24)],
                  ),
                  child: const Icon(Icons.landscape_rounded, color: Look.bronze, size: 30),
                ),
              ),
              const SizedBox(height: 36),
              const Text(
                'Turn your phone sideways',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cinzel',
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Look.parchment,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _failed
                    ? 'This browser cannot turn the screen by itself. Turn your phone, and check that auto-rotate is on.'
                    : 'Stormbound Isles is played in landscape, so the whole island fits beside your hand.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14.5, height: 1.4),
              ),
              if (canLockLandscape && !_failed) ...[
                const SizedBox(height: 28),
                ForgeButton(icon: Icons.fullscreen_rounded, label: 'Play full screen', onTap: _lock),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
