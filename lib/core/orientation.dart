/// Phones play Stormbound Isles sideways. The Android app locks itself to landscape at start;
/// a phone's browser can only be turned by the player (or, where the browser allows it, locked
/// from a tap that also makes the page full screen).
library;

export 'orientation_stub.dart' if (dart.library.js_interop) 'orientation_web.dart';
