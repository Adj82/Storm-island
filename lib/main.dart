import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'account/firestore_account_store.dart';
import 'core/app.dart';
import 'core/orientation.dart';
import 'core/prefs.dart';
import 'isles_ui/art.dart';
import 'isles_ui/start_screen.dart';
import 'isles_ui/sounds.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.load();
  // the app on a phone is held sideways; a phone's browser shows a "turn your phone" card instead
  if (!kIsWeb && _phoneSized()) await lockLandscape();
  SoundFx.enable();
  // the board's rendered art loads in the background; the flat board shows until it is ready
  unawaited(IslesArt.instance.load());
  // accounts start in the background: a returning player is signed in again, friends and invites load
  unawaited(bootAccounts());
  runApp(
    StormboundApp(
      isles: IslesLaunch.fromUri(Uri.base),
      roomCode: Uri.base.queryParameters['room']?.toUpperCase(),
      addFriend: Uri.base.queryParameters['add']?.toLowerCase(),
    ),
  );
}

/// Whether the screen is phone-sized (its shorter side under 600 logical pixels).
bool _phoneSized() {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return false;
  final v = views.first;
  return (v.physicalSize / v.devicePixelRatio).shortestSide < 600;
}
