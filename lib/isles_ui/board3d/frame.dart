/// The page that holds the 3D board: an iframe on the web, nothing elsewhere (the Android app
/// will show the same page in a WebView later, with the same messages).
library;

export 'frame_stub.dart' if (dart.library.js_interop) 'frame_web.dart';
