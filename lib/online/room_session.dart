/// One device's live view of one room: follows the room, keeps the match replayed, sends
/// heartbeats and tends the room (bots, timeouts, Quick Match start).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../isles/isles.dart';
import 'online_service.dart';
import 'room.dart';

class RoomSession extends ChangeNotifier {
  RoomSession(
    this.service,
    this.code, {
    this.tick = const Duration(seconds: 1),
    this.botDelay = const Duration(milliseconds: 800),
    this.afterRoll = Duration.zero,
  });

  final OnlineService service;
  final String code;

  /// How often the room is checked for work (bots, timeouts); checks are local, writes rare.
  final Duration tick;
  final Duration botDelay;

  /// How long a bot waits after a roll before its next move, so people see the harvest.
  final Duration afterRoll;

  Room? room;

  /// The match, replayed from the room's moves; null in the lobby.
  Game? game;

  /// Set when the room disappears or this device was removed from it.
  String? gone;

  /// Bumped every time [game] changes, for listeners that redraw the board.
  int version = 0;

  StreamSubscription<Room?>? _sub;
  Timer? _timer;
  int _lastBeat = 0;
  bool _busy = false;
  bool _seen = false;

  String? get uid => service.uid;
  int get mySeat => room?.seatOf(service.uid ?? '') ?? -1;
  bool get isHost => room != null && room!.host == service.uid;

  void start() {
    _sub = service.store
        .watch(code)
        .listen(
          _onRoom,
          onError: (Object e) {
            gone = 'Lost the connection to the room: $e';
            notifyListeners();
          },
        );
    _timer = Timer.periodic(tick, (_) => _onTick());
  }

  void _onRoom(Room? r) {
    if (r == null) {
      if (_seen) gone = 'The room was closed.';
      notifyListeners();
      return;
    }
    _seen = true;
    final old = room;
    room = r;
    if (!r.has(service.uid ?? '') && r.status == RoomStatus.lobby && old != null && old.has(service.uid ?? '')) {
      gone = 'You were removed from the room.';
    }
    if (r.status != RoomStatus.lobby) _syncGame(old, r);
    notifyListeners();
  }

  /// How many of the room's moves [game] has read (moves the engine refuses are read but
  /// skipped, the same way on every device).
  int _read = 0;

  void _syncGame(Room? old, Room r) {
    final g = game;
    if (g == null || old == null || old.seed != r.seed || r.actions.length < _read) {
      game = r.replay();
      _read = r.actions.length;
      version++;
      return;
    }
    if (r.actions.length == _read) return;
    for (var i = _read; i < r.actions.length; i++) {
      r.applyMove(g, i);
    }
    _read = r.actions.length;
    version++;
  }

  Future<void> _onTick() async {
    final r = room;
    if (r == null || _busy || r.status == RoomStatus.over || !r.has(service.uid ?? '')) return;
    _busy = true;
    try {
      final t = service.now();
      final every = r.status == RoomStatus.lobby ? lobbyHeartbeat : matchHeartbeat;
      if (t - _lastBeat >= every.inMilliseconds && t - (r.seen[service.uid] ?? 0) >= every.inMilliseconds) {
        _lastBeat = t;
        await service.heartbeat(code);
      }
      if (_needsTending(r, t)) await service.tend(code, botDelay: botDelay, afterRoll: afterRoll);
    } on Object catch (e) {
      debugPrint('Online: $e');
    } finally {
      _busy = false;
    }
  }

  /// A cheap local check, so a transaction only runs when there is likely work.
  bool _needsTending(Room r, int t) {
    if (!service.inCharge(r, t)) return false;
    if (r.status == RoomStatus.lobby) {
      return r.quickReady(t) || r.seats.any((s) => !s.bot && t - (r.seen[s.uid] ?? 0) > lobbyStaleAfter.inMilliseconds);
    }
    final g = game;
    if (g == null || g.isOver) return false;
    final wait = g.history.lastOrNull is Roll && afterRoll > botDelay ? afterRoll : botDelay;
    return (r.botPlays(g.actor, t) || t > r.deadline) && t - r.updatedAt >= wait.inMilliseconds;
  }

  /// Seconds left for the player to move, for the turn timer.
  int secondsLeft() {
    final r = room;
    if (r == null) return 0;
    return ((r.deadline - service.now()) / 1000).ceil().clamp(0, 999);
  }

  /// Plays this player's move; returns why it was refused, if it was.
  Future<String?> play(Action a) async {
    try {
      return await service.play(code, a);
    } on Object catch (e) {
      return 'Could not send your move: $e';
    }
  }

  Future<void> leave() => service.leave(code);

  /// Host only: ends the match for everyone.
  Future<void> endMatch() => service.endMatch(code);

  /// Whether the host ended the match before anyone won.
  bool get endedEarly => room?.status == RoomStatus.over && game != null && !game!.isOver;

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }
}
