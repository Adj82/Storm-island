import 'dart:async';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/accounts.dart';
import '../account/firestore_account_store.dart';

import '../isles_ui/account_screen.dart';
import '../isles_ui/crest.dart';
import '../isles_ui/look.dart';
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
      builder: (context, child) => InviteWatcher(child: SignInGate(child: child ?? const SizedBox())),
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

/// Nobody plays until they are signed in with Google and have picked a username: until then
/// this shows the sign-in screen instead of the game. The game is built only once someone is
/// in (so invite links do nothing before that), and stays underneath if they sign out.
class SignInGate extends StatefulWidget {
  const SignInGate({super.key, required this.child});
  final Widget child;

  @override
  State<SignInGate> createState() => _SignInGateState();
}

class _SignInGateState extends State<SignInGate> {
  final _gateNavigator = GlobalKey<NavigatorState>();
  Accounts? _accounts;
  bool _booting = true;
  bool _everIn = false;

  @override
  void initState() {
    super.initState();
    Accounts.current.addListener(_attach);
    _attach();
    if (Accounts.current.value == null) {
      unawaited(bootAccounts().whenComplete(() => mounted ? setState(() => _booting = false) : null));
    } else {
      _booting = false;
    }
  }

  void _attach() {
    if (identical(_accounts, Accounts.current.value)) return;
    _accounts?.removeListener(_changed);
    _accounts = Accounts.current.value?..addListener(_changed);
    _changed();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Accounts.current.removeListener(_attach);
    _accounts?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _accounts;
    final inNow = a != null && a.ready;
    if (inNow) _everIn = true;
    if (inNow) return widget.child;
    final Widget gate;
    if (a == null && _booting || a != null && !a.authKnown) {
      // restoring a returning player's sign-in: the crest, not a flash of the sign-in button
      gate = const ColoredBox(
        color: Look.deepSea,
        child: Center(child: StormCrest(size: 96)),
      );
    } else {
      // its own navigator, for the sheets and dialogs of the sign-in screen
      gate = HeroControllerScope.none(
        child: Navigator(
          key: _gateNavigator,
          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => AccountScreen(accounts: a, gate: true)),
        ),
      );
    }
    if (!_everIn) return gate;
    return Stack(
      children: [
        Offstage(child: TickerMode(enabled: false, child: widget.child)),
        gate,
      ],
    );
  }
}
