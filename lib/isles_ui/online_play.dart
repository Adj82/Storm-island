/// Online play of the new game. Each button on the home screen goes straight to its own
/// action here (find a Quick Match, make a room, join by code, rejoin), then to the room:
/// the waiting room, and then the match itself (the same table as pass & play).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Action;
import 'package:flutter/services.dart';

import '../account/accounts.dart';
import '../core/prefs.dart';
import '../isles/isles.dart';
import '../online/firestore_store.dart';
import '../online/online_service.dart';
import '../online/room.dart';
import '../online/room_session.dart';
import '../online/store.dart';
import 'account_screen.dart';
import 'fx.dart';
import 'look.dart';
import 'table_screen.dart';

/// The one connection to the game server, made on first use.
OnlineService? _shared;

/// The link that opens the game straight into a room (web builds; elsewhere just the code).
String roomLink(String code) {
  if (!kIsWeb) return code;
  final base = Uri.base;
  return base.replace(queryParameters: {'room': code}, fragment: '').toString().replaceAll('#', '');
}

/// What an online button asks for.
enum OnlineGo {
  quick('Quick Match', 'Searching the seas for players…', Icons.travel_explore_rounded, Look.bronze),
  create('Private room', 'Raising your private room…', Icons.add_home_work_rounded, Look.bronze),
  join('Join a room', 'Boarding the room…', Icons.login_rounded, Look.bronze),
  rejoin('Back to your match', 'Finding your table…', Icons.replay_rounded, Look.ember);

  const OnlineGo(this.title, this.working, this.icon, this.color);
  final String title;
  final String working;
  final IconData icon;
  final Color color;
}

/// Does one online action and then opens its room in place of itself.
class OnlinePlayScreen extends StatefulWidget {
  const OnlinePlayScreen({super.key, required this.go, this.code, this.service, this.invite = const []});

  final OnlineGo go;

  /// The room code, for [OnlineGo.join] and [OnlineGo.rejoin].
  final String? code;

  /// For tests: a service with an in-memory store instead of Firebase.
  final OnlineService? service;

  /// Friends (uids) to invite once the private room is made.
  final List<String> invite;

  @override
  State<OnlinePlayScreen> createState() => _OnlinePlayScreenState();
}

class _OnlinePlayScreenState extends State<OnlinePlayScreen> {
  final name = TextEditingController(text: Prefs.name.value);
  bool needName = Prefs.name.value.trim().isEmpty;
  String? problem;

  @override
  void initState() {
    super.initState();
    if (!needName) _go();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  String get _name {
    final n = Prefs.name.value.trim();
    return n.isEmpty ? 'Player' : (n.length > 20 ? n.substring(0, 20) : n);
  }

  void _submitName() {
    if (name.text.trim().isEmpty) return;
    Prefs.name.value = name.text.trim();
    setState(() => needName = false);
    _go();
  }

  Future<void> _go() async {
    setState(() => problem = null);
    try {
      var s = widget.service ?? _shared;
      if (s == null) {
        final why = await startFirebase();
        if (why != null) throw RoomError(why);
        s = _shared = OnlineService(FirestoreRoomStore());
      }
      await s.signIn();
      final code = switch (widget.go) {
        OnlineGo.quick => await s.quickMatch(_name),
        OnlineGo.create => await s.createPrivateRoom(_name),
        OnlineGo.join => await s.joinRoom(widget.code ?? '', _name),
        OnlineGo.rejoin => await _rejoin(s),
      };
      for (final friend in widget.invite) {
        unawaited(
          Accounts.current.value?.invite(friend, code).catchError((Object e) => debugPrint('Invite failed: $e')),
        );
      }
      if (!mounted) return;
      Prefs.islesRoom.value = code;
      final service = s;
      await Navigator.of(context).pushReplacement(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, _, _) => RoomScreen(service, code),
          transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
        ),
      );
    } on RoomError catch (e) {
      if (mounted) setState(() => problem = e.message);
    } on Object catch (e) {
      if (mounted) setState(() => problem = 'Something went wrong: $e');
    }
  }

  Future<String> _rejoin(OnlineService s) async {
    final code = widget.code ?? '';
    final room = await s.store.watch(code).first.timeout(const Duration(seconds: 8));
    if (room == null || !room.has(s.uid!) || room.status == RoomStatus.over) {
      Prefs.islesRoom.value = '';
      throw const RoomError('That match is over.');
    }
    return code;
  }

  @override
  Widget build(BuildContext context) {
    final go = widget.go;
    final Widget body;
    if (needName) {
      body = Panel(
        key: const Key('nameStep'),
        accent: go.color,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.sailing, size: 44, color: go.color),
            const SizedBox(height: 12),
            const Text(
              'What do we call you, captain?',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Cinzel', fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Other players see this name at the table.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60),
            ),
            const SizedBox(height: 18),
            TextField(
              key: const Key('nameField'),
              controller: name,
              autofocus: true,
              maxLength: 20,
              onSubmitted: (_) => _submitName(),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'Your name',
                filled: true,
                fillColor: Colors.black38,
                prefixIcon: const Icon(Icons.person),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: name,
              builder: (context, v, _) => ForgeButton(
                key: const Key('nameGo'),
                label: go.title,
                icon: go.icon,
                metal: go == OnlineGo.rejoin ? Metal.ember : Metal.bronze,
                onTap: v.text.trim().isEmpty ? null : _submitName,
              ),
            ),
          ],
        ),
      );
    } else if (problem != null) {
      body = Panel(
        key: const Key('problem'),
        accent: _alarm,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.thunderstorm_rounded, size: 48, color: _alarm),
            const SizedBox(height: 12),
            Text(
              problem!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Back'),
                  ),
                ),
                if (widget.go == OnlineGo.quick || widget.go == OnlineGo.create) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: ForgeButton(label: 'Try again', icon: Icons.refresh, onTap: _go),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    } else {
      body = Column(
        key: const Key('working'),
        mainAxisSize: MainAxisSize.min,
        children: [
          _Ripples(icon: go.icon, color: go.color),
          const SizedBox(height: 24),
          Text(
            go.working,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Cinzel',
              fontSize: 22,
              fontWeight: FontWeight.w700,
              shadows: [Shadow(color: Colors.black, blurRadius: 10)],
            ),
          ),
          if (widget.code != null && widget.code!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              widget.code!.toUpperCase(),
              style: TextStyle(fontFamily: 'Cinzel', fontSize: 18, letterSpacing: 6, color: go.color),
            ),
          ],
        ],
      );
    }
    return Scaffold(
      backgroundColor: Look.deepSea,
      body: Stack(
        children: [
          const Positioned.fill(child: StormBackdrop()),
          SafeArea(
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: AnimatedSwitcher(duration: const Duration(milliseconds: 300), child: body),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Rings spreading out from an icon, like ripples on dark water.
class _Ripples extends StatefulWidget {
  const _Ripples({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  State<_Ripples> createState() => _RipplesState();
}

class _RipplesState extends State<_Ripples> {
  // 30 steps a second, not the screen's rate (see [SlowLoop])
  final c = SlowLoop(period: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    c.attach(context);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final col = widget.color;
    return SizedBox(
      width: 180,
      height: 180,
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            for (var k = 0; k < 3; k++)
              Builder(
                builder: (context) {
                  final t = (c.value + k / 3) % 1;
                  return Container(
                    width: 60 + 120 * t,
                    height: 60 + 120 * t,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: col.withValues(alpha: 0.6 * (1 - t)), width: 1.5),
                    ),
                  );
                },
              ),
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(colors: [Color(0xFF2E2720), Color(0xFF120E0B)]),
                border: Border.all(color: col, width: 2),
                boxShadow: [
                  BoxShadow(color: col.withValues(alpha: 0.25), blurRadius: 24),
                  const BoxShadow(color: Colors.black87, blurRadius: 12, offset: Offset(0, 4)),
                ],
              ),
              child: Icon(widget.icon, color: col, size: 34),
            ),
          ],
        ),
      ),
    );
  }
}

/// A room: the waiting room until the match starts, then the match.
class RoomScreen extends StatefulWidget {
  const RoomScreen(this.service, this.code, {super.key, this.tick = const Duration(seconds: 1)});
  final OnlineService service;
  final String code;
  final Duration tick;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  late final session = RoomSession(
    widget.service,
    widget.code,
    tick: widget.tick,
    botDelay: const Duration(milliseconds: 1400),
    afterRoll: const Duration(milliseconds: 3000),
  );
  late final Timer _clock = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted && session.room?.status == RoomStatus.lobby) setState(() {});
  });
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    session.addListener(_changed);
    session.start();
    _clock;
  }

  void _changed() {
    if (!mounted) return;
    final gone = session.gone;
    if (gone != null && !_leaving) {
      _leaving = true;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(gone)));
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _clock.cancel();
    session.removeListener(_changed);
    session.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    final room = session.room;
    if (room != null && room.status == RoomStatus.playing) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Leave the match?'),
          content: const Text('A bot takes your seat for the rest of the match. You cannot come back to it.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
          ],
        ),
      );
      if (ok != true) return;
    }
    _leaving = true;
    if (room != null && room.status != RoomStatus.over) {
      unawaited(session.leave().catchError((Object _) {}));
    }
    Prefs.islesRoom.value = '';
    if (mounted) Navigator.of(context).pop();
  }

  bool _counted = false;

  /// Adds a finished match to the signed-in player's record (once).
  void _count(Room room) {
    if (_counted || room.winner < 0) return;
    final seat = room.seatOf(widget.service.uid ?? '');
    if (seat < 0) return;
    _counted = true;
    unawaited(
      Accounts.current.value?.recordMatch(
        room.code,
        won: room.winner == seat,
        players: [for (final s in room.seats) s.name],
        others: [
          for (final s in room.seats)
            if (!s.bot && s.uid.isNotEmpty) s.uid,
        ],
      ),
    );
  }

  Future<void> _inviteFriends(Room room) async {
    final a = Accounts.current.value;
    if (a == null || !a.signedIn || a.profile == null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen()));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Look.panel,
      showDragHandle: true,
      builder: (context) => _InviteSheet(accounts: a, room: room),
    );
  }

  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on RoomError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } on Object catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = session.room;
    final Widget body;
    if (room == null) {
      body = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (session.endedEarly) {
      Prefs.islesRoom.value = '';
      body = _endedByHost(room);
    } else if (room.status != RoomStatus.lobby && session.game != null) {
      if (room.status == RoomStatus.over) {
        Prefs.islesRoom.value = '';
        _count(room);
      }
      body = TableScreen.online(session, key: ValueKey('table-${room.seed}'));
    } else {
      body = _lobby(room);
    }
    return PopScope(
      canPop: _leaving || room?.status == RoomStatus.over,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: body,
    );
  }

  Widget _endedByHost(Room room) {
    return _Backdrop(
      child: Panel(
        accent: _alarm,
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.stop_circle_outlined, size: 64, color: _alarm),
            const SizedBox(height: 12),
            const Text(
              'Match ended',
              style: TextStyle(fontFamily: 'Cinzel', fontSize: 28, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              session.isHost ? 'You ended the match. Nobody wins.' : 'The host ended the match. Nobody wins.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 20),
            ForgeButton(
              key: const Key('endedHome'),
              label: 'Back home',
              icon: Icons.home_rounded,
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lobby(Room room) {
    final service = widget.service;
    final host = session.isHost;
    final t = service.now();
    final waited = Duration(milliseconds: (t - room.createdAt).clamp(0, 1 << 31));
    final glow = room.isPrivate ? Look.bronze : Look.ember;
    String? quickNote;
    if (!room.isPrivate) {
      final n = room.seats.length;
      if (n >= Rules.minPlayers) {
        final left = quickStartWithThree - waited;
        quickNote = left.isNegative ? 'Starting…' : 'Starting in ${left.inSeconds + 1}s unless a 4th player joins…';
      } else {
        final left = quickFillWithBots - waited;
        quickNote = left.isNegative
            ? 'Filling the table with bots…'
            : 'Looking for players… bots join in ${left.inSeconds + 1}s if nobody comes.';
      }
    }
    final short = isShortScreen(context);
    final top = <Widget>[
      Text(
        room.isPrivate ? 'PRIVATE ROOM' : 'QUICK MATCH',
        textAlign: TextAlign.center,
        style: Look.label.copyWith(fontSize: 15, letterSpacing: 5, color: glow),
      ),
      const SizedBox(height: 12),
      if (room.isPrivate)
        Panel(
          accent: Look.bronze,
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Text('Share this code with your friends', style: TextStyle(color: Colors.white60)),
              const SizedBox(height: 6),
              SelectableText(
                room.code,
                key: const Key('roomCode'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cinzel',
                  fontSize: short ? 36 : 46,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 10,
                  color: const Color(0xFFE2C27F),
                  shadows: const [Shadow(color: Colors.black, blurRadius: 12, offset: Offset(0, 3))],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => _copy(room.code, 'Code copied'),
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy code'),
                  ),
                  if (kIsWeb)
                    TextButton.icon(
                      onPressed: () => _copy(roomLink(room.code), 'Invite link copied'),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Copy invite link'),
                    ),
                  TextButton.icon(
                    key: const Key('inviteFriends'),
                    onPressed: room.full ? null : () => _inviteFriends(room),
                    icon: const Icon(Icons.group_add_rounded, size: 18),
                    label: const Text('Invite friends'),
                  ),
                ],
              ),
            ],
          ),
        )
      else
        Panel(
          accent: Look.ember,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Look.ember),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(quickNote!, style: const TextStyle(fontSize: 16))),
            ],
          ),
        ),
    ];
    final seats = <Widget>[
      for (var i = 0; i < Rules.maxPlayers; i++) ...[
        _SeatTile(
          index: i,
          seat: i < room.seats.length ? room.seats[i] : null,
          you: i < room.seats.length && room.seats[i].uid == service.uid,
          isHost: i < room.seats.length && !room.seats[i].bot && room.seats[i].uid == room.host && room.isPrivate,
          onRemove: host && room.isPrivate && i > 0 && i < room.seats.length
              ? () => _try(() => service.removeSeat(room.code, i))
              : null,
        ),
        const SizedBox(height: 8),
      ],
      if (room.isPrivate) ...[
        const SizedBox(height: 8),
        if (host) ...[
          OutlinedButton.icon(
            key: const Key('addBot'),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.symmetric(vertical: short ? 10 : 14),
              backgroundColor: const Color(0xD9110D0A),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: room.seats.length >= Rules.maxPlayers ? null : () => _try(() => service.addBot(room.code)),
            icon: const Icon(Icons.smart_toy_rounded),
            label: const Text('Add a bot'),
          ),
          const SizedBox(height: 10),
          ForgeButton(
            key: const Key('startMatch'),
            label: room.canStart
                ? 'Start the match (${room.seats.length} players)'
                : 'Needs ${Rules.minPlayers - room.seats.length} more to start',
            icon: Icons.flag_rounded,
            onTap: room.canStart ? () => _try(() => service.startRoom(room.code)) : null,
          ),
        ] else
          const Text(
            'Waiting for the host to start the match…',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
      ],
      const SizedBox(height: 8),
      TextButton(
        onPressed: _leave,
        child: const Text('Leave the room', style: TextStyle(color: Colors.white54)),
      ),
    ];
    Widget column(List<Widget> children) =>
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    return _Backdrop(
      onBack: _leave,
      wide: short,
      // a phone held sideways: the code on the left, the seats and the start on the right, so
      // everything fits without scrolling
      child: short
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: column(top)),
                const SizedBox(width: 20),
                Expanded(child: column(seats)),
              ],
            )
          : column([...top, const SizedBox(height: 16), ...seats]),
    );
  }

  void _copy(String text, String said) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(said), duration: const Duration(seconds: 2)));
  }
}

/// The backdrop and frame of the online screens.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.child, this.onBack, this.wide = false});
  final Widget child;
  final VoidCallback? onBack;

  /// Two columns side by side (a phone held sideways), not one narrow one.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Look.deepSea,
      body: Stack(
        children: [
          const Positioned.fill(child: StormBackdrop()),
          SafeArea(
            child: Stack(
              children: [
                Center(
                  child: SingleChildScrollView(
                    padding: isShortScreen(context)
                        ? const EdgeInsets.fromLTRB(56, 12, 56, 12)
                        : const EdgeInsets.fromLTRB(20, 48, 20, 20),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 860 : 480),
                      child: child,
                    ),
                  ),
                ),
                if (onBack != null)
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton(tooltip: 'Leave', icon: const Icon(Icons.arrow_back_rounded), onPressed: onBack),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Red for what went wrong or ended.
const _alarm = Color(0xFFE0806A);

/// A seat in the waiting room: the player's seal and name on stone, tinted with their colour.
class _SeatTile extends StatelessWidget {
  const _SeatTile({required this.index, required this.seat, required this.you, required this.isHost, this.onRemove});
  final int index;
  final RoomSeat? seat;
  final bool you, isHost;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final s = seat;
    final col = Look.player(index);
    final short = isShortScreen(context);
    if (s == null) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: short ? 10 : 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Look.bronze.withValues(alpha: 0.18)),
          color: const Color(0xD9110D0A),
        ),
        child: Row(
          children: [
            const Icon(Icons.hourglass_empty_rounded, size: 20, color: Colors.white24),
            const SizedBox(width: 12),
            Text(
              index < Rules.minPlayers ? 'Waiting for a player…' : 'Open seat (optional)',
              style: const TextStyle(color: Colors.white38),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: short ? 5 : 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(colors: [Color.lerp(const Color(0xFF1E1813), col, 0.22)!, const Color(0xF2110D0A)]),
        border: Border.all(color: you ? Look.bronze : Look.bronze.withValues(alpha: 0.3), width: you ? 1.6 : 1),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Row(
        children: [
          Sigil(index, s.name, size: short ? 30 : 36),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${s.name}${you ? ' (you)' : ''}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Look.parchment),
            ),
          ),
          if (s.bot)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Tooltip(
                message: 'Bot',
                child: Icon(Icons.smart_toy, size: 18, color: Colors.white38),
              ),
            ),
          if (isHost)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Look.bronze),
              ),
              child: const Text(
                'HOST',
                style: TextStyle(fontFamily: 'Cinzel', fontSize: 10, letterSpacing: 1.5, color: Look.bronze),
              ),
            ),
          if (onRemove != null)
            IconButton(tooltip: 'Remove', icon: const Icon(Icons.close_rounded), onPressed: onRemove),
        ],
      ),
    );
  }
}

/// Your friends, online first, each with a button that sends them this room.
class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.accounts, required this.room});
  final Accounts accounts;
  final Room room;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final sent = <String>{};

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.accounts,
    builder: (context, _) {
      final a = widget.accounts;
      final t = a.now();
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const Padding(padding: EdgeInsets.only(bottom: 10), child: SectionLabel('INVITE FRIENDS')),
              if (a.friends.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No friends yet. Add some from your account.', style: TextStyle(color: Colors.white60)),
                ),
              for (final f in a.friends)
                ListTile(
                  key: Key('inviteSheet-${f.uid}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Avatar(name: f.name, photo: f.photo, emblem: f.emblem, online: f.onlineAt(t)),
                  title: Text(f.name),
                  subtitle: Text(f.onlineAt(t) ? 'online' : '@${f.username}'),
                  trailing: widget.room.has(f.uid)
                      ? const Text('At the table', style: TextStyle(color: Colors.white54))
                      : sent.contains(f.uid)
                      ? const Text('Invited', style: TextStyle(color: Look.bronze))
                      : FilledButton(
                          onPressed: () async {
                            try {
                              await a.invite(f.uid, widget.room.code);
                              if (mounted) setState(() => sent.add(f.uid));
                            } on Object catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
                              }
                            }
                          },
                          child: const Text('Invite'),
                        ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
