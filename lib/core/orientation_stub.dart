import 'package:flutter/services.dart';

/// Holds the app sideways. In the app this always works.
Future<bool> lockLandscape() async {
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  return true;
}

/// Whether a tap can turn the screen for the player (the app turns by itself at start).
bool get canLockLandscape => false;
