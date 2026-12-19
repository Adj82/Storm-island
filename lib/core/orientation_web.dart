import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Makes the page full screen and holds it sideways. Browsers only allow this from a tap, and
/// only some do (Chrome on Android does; Safari on iPhone does not).
Future<bool> lockLandscape() async {
  try {
    final doc = web.document;
    if (doc.fullscreenElement == null) await doc.documentElement!.requestFullscreen().toDart;
    await web.window.screen.orientation.lock('landscape').toDart;
    return true;
  } catch (_) {
    return false;
  }
}

/// Whether this browser can go full screen, which locking the turn needs.
bool get canLockLandscape {
  try {
    return web.document.fullscreenEnabled;
  } catch (_) {
    return false;
  }
}
