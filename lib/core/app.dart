import 'dart:async';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/accounts.dart';

import '../isles_ui/account_screen.dart';
import '../isles_ui/online_play.dart';
import '../isles_ui/start_screen.dart';

class StormboundApp extends StatelessWidget {
  const StormboundApp({super.key, this.isles, this.roomCode, this.addFriend});

  final IslesLaunch? isles;

  /// A new-game online room from an invite link (`?room=CODE`).
  final String? roomCode;

  /// A username from an add-me link (`?add=name`).
  final String? addFriend;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Stormbound Isles',
      debugShowCheckedModeBanner: false,
      theme: stormboundTheme(),
      navigatorKey: appNavigator,
      scaffoldMessengerKey: appMessenger,
      builder: (context, child) => InviteWatcher(child: child ?? const SizedBox()),
      home: isles != null
          ? isles!.screen()
          : roomCode != null
          ? _WithHome(
              child: OnlinePlayScreen(go: OnlineGo.join, code: roomCode),
            )
          : addFriend != null
          ? _WithHome(child: AccountScreen(addUsername: addFriend))
          : const IslesHomeScreen(),
    );
  }
}

/// Opens [child] on top of the home screen, so its back button leads home.
class _WithHome extends StatefulWidget {
  const _WithHome({required this.child});
  final Widget child;

  @override
  State<_WithHome> createState() => _WithHomeState();
}

class _WithHomeState extends State<_WithHome> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => widget.child));
    });
  }

  @override
  Widget build(BuildContext context) => const IslesHomeScreen();
}

/// The app's dark medieval look: bronze on stone, ember for what is urgent, Cinzel for titles.
ThemeData stormboundTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF8A6A3A), brightness: Brightness.dark).copyWith(
    primary: const Color(0xFFC8963E),
    onPrimary: const Color(0xFF1A130A),
    secondary: const Color(0xFFFF9A3C),
    surface: const Color(0xFF17130F),
    surfaceContainerHighest: const Color(0xFF2A231B),
  );
  const display = TextStyle(fontFamily: 'Cinzel', fontWeight: FontWeight.w700, letterSpacing: 0.5);
  return ThemeData(
    fontFamily: 'Roboto',
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: const Color(0xFF070A0C),
    cardTheme: const CardThemeData(margin: EdgeInsets.symmetric(vertical: 4), color: Color(0xFF1E1913)),
    textTheme: const TextTheme(
      displaySmall: display,
      headlineLarge: display,
      headlineMedium: display,
      headlineSmall: display,
      titleLarge: display,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF1B1611)),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF2A231B),
      contentTextStyle: TextStyle(color: Color(0xFFEDE3CB), fontFamily: 'Roboto'),
    ),
  );
}

final appNavigator = GlobalKey<NavigatorState>();
final appMessenger = GlobalKey<ScaffoldMessengerState>();

/// Pops up a friend's invite wherever the player is, with a button that joins the room.
class InviteWatcher extends StatefulWidget {
  const InviteWatcher({super.key, required this.child});
  final Widget child;

  @override
  State<InviteWatcher> createState() => _InviteWatcherState();
}

class _InviteWatcherState extends State<InviteWatcher> {
  Accounts? _accounts;
  final _shown = <String>{};

  @override
  void initState() {
    super.initState();
    Accounts.current.addListener(_attach);
    _attach();
  }

  void _attach() {
    if (identical(_accounts, Accounts.current.value)) return;
    _accounts?.removeListener(_check);
    _accounts = Accounts.current.value?..addListener(_check);
    _check();
  }

  void _check() {
    final a = _accounts;
    if (a == null) return;
    for (final i in a.invites) {
      final key = '${i.id}@${i.createdAt}';
      if (!_shown.add(key)) continue;
      _show(a, i);
    }
  }

  void _show(Accounts a, GameInvite i) {
    appMessenger.currentState?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 12),
        content: Text('${i.fromName} invites you to a match'),
        action: SnackBarAction(
          label: 'Join',
          onPressed: () {
            unawaited(a.dismissInvite(i));
            appNavigator.currentState?.push(
              MaterialPageRoute<void>(
                builder: (_) => OnlinePlayScreen(go: OnlineGo.join, code: i.room),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    Accounts.current.removeListener(_attach);
    _accounts?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
