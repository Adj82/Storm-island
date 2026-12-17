import 'package:flutter/widgets.dart';

/// No 3D board here: [supported] is false and the game shows the 2D board.
class BoardFrame {
  BoardFrame(void Function(String type, Object? data) onMessage);

  static const supported = false;

  Widget view() => const SizedBox.shrink();
  void send(String type, Object? data) {}
  void setVisible(bool visible) {}
  void setInteractive(bool interactive) {}
  void dispose() {}
}
