import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// The 3D board's page (tools/art/board3d/viewer.html, copied into the web build by
/// tools/art/board3d/add_to_build.sh) in an iframe on the same site, and the messages to and from it.
///
/// An iframe keeps the board's importmap, styles and keys apart from Flutter's page, and gives it
/// its own window size, which its camera uses.
class BoardFrame {
  BoardFrame(this._onMessage) {
    _listener = ((web.MessageEvent e) {
      // only the board's own page, on this site, is listened to
      if (e.origin != web.window.location.origin) return;
      final data = e.data;
      if (!data.isA<JSString>()) return;
      Object? m;
      try {
        m = jsonDecode((data as JSString).toDart);
      } on FormatException {
        return;
      }
      if (m is! Map<String, dynamic> || m['type'] is! String) return;
      _onMessage(m['type'] as String, m['data']);
    }).toJS;
    web.window.addEventListener('message', _listener);
  }

  static const supported = true;

  /// Where the page is, from the app's own address, and where tools/art/board3d/add_to_build.sh
  /// puts its models (a versioned folder, so browsers can keep them: see vercel.json).
  static const src = 'board3d/viewer.html?full=1&embed=1&models=models/v1/&plaques=models/v1/plaques/';

  final void Function(String type, Object? data) _onMessage;
  late final JSFunction _listener;
  web.HTMLIFrameElement? _frame;
  bool _visible = false, _interactive = true;

  late final Widget _view = HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final f = element as web.HTMLIFrameElement;
      f.src = src;
      f.allow = 'autoplay';
      f.style
        ..border = 'none'
        ..width = '100%'
        ..height = '100%'
        ..display = 'block'
        ..background = '#070b12';
      _frame = f;
      _apply();
    },
  );

  /// The iframe, made once: rebuilding it would reload the page and build the island again.
  Widget view() => _view;

  void send(String type, Object? data) {
    final w = _frame?.contentWindow;
    if (w == null) return;
    w.postMessage(jsonEncode({'type': type, 'data': data}).toJS, web.window.location.origin.toJS);
  }

  /// Hidden while the island loads (the 2D board shows meanwhile).
  void setVisible(bool visible) {
    _visible = visible;
    _apply();
  }

  /// Off while a dialog or menu is open over the board: otherwise the iframe takes its clicks.
  void setInteractive(bool interactive) {
    _interactive = interactive;
    _apply();
  }

  void _apply() {
    final f = _frame;
    if (f == null) return;
    f.style
      ..visibility = _visible ? 'visible' : 'hidden'
      ..pointerEvents = _visible && _interactive ? 'auto' : 'none';
  }

  void dispose() {
    web.window.removeEventListener('message', _listener);
    _frame = null;
  }
}
