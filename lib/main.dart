import 'dart:async';

import 'package:flutter/material.dart';

import 'core/app.dart';
import 'core/prefs.dart';
import 'isles_ui/art.dart';
import 'isles_ui/start_screen.dart';
import 'isles_ui/sounds.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.load();
  SoundFx.enable();
  // the board's rendered art loads in the background; the flat board shows until it is ready
  unawaited(IslesArt.instance.load());
  runApp(
    StormboundApp(isles: IslesLaunch.fromUri(Uri.base), roomCode: Uri.base.queryParameters['room']?.toUpperCase()),
  );
}
