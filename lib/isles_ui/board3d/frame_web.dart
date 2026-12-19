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
  BoardFrame(this._onMessage, {void Function()? onPageLoad}) : _onPageLoad = onPageLoad {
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
  /// puts its models (a versioned folder, so browsers can keep them: see vercel.json). The number
  /// plaques and the harbours' resource pictures are the app's own (assets/isles/plaques and
  /// icons), which the 2D board has usually fetched.
  static const src =
      'board3d/viewer.html?full=1&embed=1&models=$_models/&plaques=../assets/assets/isles/plaques/&plaqueType=webp'
      '&icons=../assets/assets/isles/icons/';
  static const _models = 'models/v2';

  final void Function(String type, Object? data) _onMessage;
  final void Function()? _onPageLoad;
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
        ..background = '#070b12'
        // fades in over the 2D board drawn beneath it, and back out if it has to reload
        ..transition = 'opacity ${fade.inMilliseconds}ms ease-out';
      // the board's own page has loaded (not a blank frame): it says hello straight away
      f.addEventListener(
        'load',
        ((web.Event _) {
          if (_frame?.contentWindow?.location.href.contains('board3d/viewer.html') ?? false) _onPageLoad?.call();
        }).toJS,
      );
      _frame = f;
      _apply();
    },
  );

  /// The board's files the first match will need (its page's scripts, the island's models and
  /// the pictures they share: about 20 MB sent), fetched at low priority while the player is
  /// still on the home screen, so the first match opens on the 3D board sooner. The browser keeps
  /// them (vercel.json), so later visits fetch nothing.
  static void prefetch() {
    if (_prefetched) return;
    _prefetched = true;
    void fetchLater(String href) {
      final link = web.document.createElement('link') as web.HTMLLinkElement
        ..rel = 'prefetch'
        ..href = href;
      web.document.head?.append(link);
    }

    fetchLater('board3d/viewer.html');
    fetchLater('board3d/vendor/three/build/three.module.min.js');
    // the models and their pictures, as the build lists them (add_to_build.sh)
    () async {
      try {
        final r = await web.window.fetch('board3d/$_models/files.txt'.toJS).toDart;
        if (!r.ok) return;
        for (final f in (await r.text().toDart).toDart.split('\n')) {
          if (f.trim().isNotEmpty) fetchLater('board3d/$_models/${f.trim()}');
        }
      } on Object {
        // no list (a build without the 3D board): the board fetches what it needs when it opens
      }
    }();
  }

  static bool _prefetched = false;

  /// The iframe, made once: rebuilding it would reload the page and build the island again.
  Widget view() => _view;

  void send(String type, Object? data) {
    final w = _frame?.contentWindow;
    if (w == null) return;
    w.postMessage(jsonEncode({'type': type, 'data': data}).toJS, web.window.location.origin.toJS);
  }

  /// How long the board takes to fade in over the 2D board (and out again).
  static const fade = Duration(milliseconds: 450);

  /// Loads the board's page again, from scratch (after the GPU took its picture away).
  void reload() => _frame?.contentWindow?.location.reload();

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
      ..opacity = _visible ? '1' : '0'
      ..pointerEvents = _visible && _interactive ? 'auto' : 'none';
  }

  void dispose() {
    web.window.removeEventListener('message', _listener);
    _frame = null;
  }
}
