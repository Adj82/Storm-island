// Renders the crest to the app icons and the favicon.
//
//   flutter test tools/shots/crest_icons_test.dart
//
// Writes web/favicon.png, web/icons/*.png and android/app/src/main/res/mipmap-*/ic_launcher.png,
// plus tools/art/out/shots/crest_*.png to look at. Not part of the test suite.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles_ui/crest.dart';

Future<void> render(String path, int size, {bool ring = true, Color? background, double t = 0.02}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  if (background != null) canvas.drawRect(Rect.fromLTWH(0, 0, s, s), Paint()..color = background);
  // the maskable icon is cropped to a circle of 80%: keep the ring inside it
  CrestPainter(t: t, ring: ring).paint(canvas, Size.square(s));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<void> renderPadded(String path, int size, double scale, Color background) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  canvas.drawRect(Rect.fromLTWH(0, 0, s, s), Paint()..color = background);
  final inner = s * scale;
  canvas.translate((s - inner) / 2, (s - inner) / 2);
  CrestPainter(t: 0.02).paint(canvas, Size.square(inner));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  test('crest icons', () async {
    const bg = Color(0xFF070D12);
    for (final (t, n) in [(0.012, 'flash'), (0.2, 'calm'), (0.45, 'glow')]) {
      await render('tools/art/out/shots/crest_$n.png', 512, t: t);
    }
    await render('web/favicon.png', 32);
    await render('web/icons/Icon-192.png', 192, background: bg);
    await render('web/icons/Icon-512.png', 512, background: bg);
    await renderPadded('web/icons/Icon-maskable-192.png', 192, 0.8, bg);
    await renderPadded('web/icons/Icon-maskable-512.png', 512, 0.8, bg);
    for (final (dir, px) in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]) {
      await render('android/app/src/main/res/mipmap-$dir/ic_launcher.png', px);
    }
  });
}
