/// Online play: Quick Match with random players, private rooms joined by code, and the
/// moves of a match. Every change is a transaction on the room, so two devices acting at
/// once never overwrite each other.
library;

import 'dart:async';
import 'dart:math' as math;

import '../isles/isles.dart';
import 'room.dart';
import 'store.dart';

/// Quick Match rooms older than this are not joined (their players have likely gone).
const _quickRoomMaxAge = Duration(minutes: 5);

class OnlineService {
  OnlineService(this.store, {int Function()? clock, math.Random? random})
    : now = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
      _random = random ?? math.Random.secure();

  final RoomStore store;
  final int Function() now;
  final math.Random _random;

  String? _uid;

  /// This device's user id; null until [signIn].
  String? get uid => _uid;

  Future<String> signIn() async => _uid = await store.signIn();

  String get _me {
    final u = _uid;
    if (u == null) throw StateError('Sign in first.');
    return u;
  }

  // ---- Rooms ----------------------------------------------------------------------------------

  /// Makes a private room and returns its code.
  Future<String> createPrivateRoom(String name) async {
    await signIn();
    for (var tries = 0; tries < 8; tries++) {
      final code = newRoomCode(_random);
      final made = await store.transact(code, (room, write) {
        if (room != null) return false; // that code is taken: pick another
        write(Room.create(code: code, isPrivate: true, uid: _me, name: name, now: now()));
        return true;
      });
      if (made) return code;
    }
    throw const RoomError('Could not make a room. Try again.');
  }

  /// Joins the room with [typedCode]; returns its code. Rejoining a room you are in is fine,
  /// even after its match started.
  Future<String> joinRoom(String typedCode, String name) async {
    await signIn();
    final code = normalizeCode(typedCode);
    if (!looksLikeCode(code)) throw const RoomError('Room codes are 6 letters and numbers.');
    await store.transact(code, (room, write) {
      if (room == null) throw const RoomError('No room has that code.');
      final t = now();
      if (room.has(_me)) {
        // Back at the table (after a refresh or a lost connection).
        room.seen[_me] = t;
        write(room);
        return;
      }
      if (room.status != RoomStatus.lobby) throw const RoomError('That match has already started.');
      if (room.full) throw const RoomError('That room is full.');
      room.seats.add(RoomSeat(uid: _me, name: room.uniqueName(name)));
      room.seen[_me] = t;
      room.updatedAt = t;
      write(room);
    });
    return code;
  }

  /// Finds a Quick Match room with space, or opens a new one; returns its code.
  Future<String> quickMatch(String name) async {
    await signIn();
    final t = now();
    final rooms = await store.openQuickRooms();
    for (final r in rooms) {
      if (t - r.createdAt > _quickRoomMaxAge.inMilliseconds) continue;
      if (r.has(_me)) return r.code;
      final joined = await store.transact(r.code, (room, write) {
        if (room == null || room.isPrivate || room.status != RoomStatus.lobby) return false;
        final t = now();
        room.dropStale(t);
        if (room.seats.isEmpty || room.full) return false;
        room.seats.add(RoomSeat(uid: _me, name: room.uniqueName(name)));
        room.seen[_me] = t;
        room.updatedAt = t;
        write(room);
        return true;
      });
      if (joined) return r.code;
    }
    for (var tries = 0; tries < 8; tries++) {
      final code = newRoomCode(_random);
      final made = await store.transact(code, (room, write) {
        if (room != null) return false;
        write(Room.create(code: code, isPrivate: false, uid: _me, name: name, now: now()));
        return true;
      });
      if (made) return code;
    }
    throw const RoomError('Could not find a match. Try again.');
  }

  /// Leaves a room. In a lobby the seat is freed (the host role passes on); in a match a bot
  /// takes over the seat for good.
  Future<void> leave(String code) async {
    await signIn();
    await store.transact(code, (room, write) {
      if (room == null) return;
      final i = room.seatOf(_me);
      if (i < 0) return;
      final t = now();
      switch (room.status) {
        case RoomStatus.lobby:
          room.seats.removeAt(i);
          room.seen.remove(_me);
        case RoomStatus.playing:
          room.seats[i] = RoomSeat.bot(room.seats[i].name);
        case RoomStatus.over:
          return;
      }
      room.updatedAt = t;
      write(_withHost(room));
    });
  }

  /// The host ends a running match for everyone. Nobody wins.
  Future<void> endMatch(String code) async {
    await signIn();
    return store.transact(code, (room, write) {
      if (room == null) throw const RoomError('That room is gone.');
      if (room.host != _me) throw const RoomError('Only the host can end the match.');
      if (room.status != RoomStatus.playing) return;
      room.status = RoomStatus.over;
      room.winner = -1;
      room.updatedAt = now();
      write(room);
    });
  }

  /// The host is kept in the room's first human seat (rules check `host` for private-room changes).
  Room _withHost(Room room) {
    final firstHuman = room.seats.where((s) => !s.bot).firstOrNull;
    if (firstHuman == null || firstHuman.uid == room.host) return room;
    final m = room.toMap()..['host'] = firstHuman.uid;
    return Room.fromMap(m.cast<String, dynamic>());
  }

  /// The host of a private room adds a bot to the next free seat.
  Future<void> addBot(String code) => _hostEdit(code, (room) {
    if (room.seats.length >= Rules.maxPlayers) throw const RoomError('The table is full.');
    room.seats.add(RoomSeat.bot(room.freeBotName()));
  });

  /// The host of a private room removes the player or bot in [seat].
  Future<void> removeSeat(String code, int seat) => _hostEdit(code, (room) {
    if (seat <= 0 || seat >= room.seats.length) return;
    final s = room.seats.removeAt(seat);
    if (!s.bot) room.seen.remove(s.uid);
  });

  /// The host of a private room starts the match (3 or 4 seats).
  Future<void> startRoom(String code) => _hostEdit(code, (room) {
    if (room.seats.length < Rules.minPlayers) {
      throw const RoomError('A match needs at least ${Rules.minPlayers} players. Add a bot or wait for friends.');
    }
    room.start(_newSeed(), now());
  });

  Future<void> _hostEdit(String code, void Function(Room room) change) async {
    await signIn();
    return store.transact(code, (room, write) {
      if (room == null) throw const RoomError('That room is gone.');
      if (room.host != _me) throw const RoomError('Only the host can do that.');
      if (room.status != RoomStatus.lobby) throw const RoomError('The match has already started.');
      change(room);
      room.seen[_me] = now();
      room.updatedAt = now();
      write(room);
    });
  }

  int _newSeed() => _random.nextInt(0x7fffffff);

  /// Tells the room this device is still here.
  Future<void> heartbeat(String code) async {
    await signIn();
    return store.transact(code, (room, write) {
      if (room == null || !room.has(_me) || room.status == RoomStatus.over) return;
      room.seen[_me] = now();
      write(room);
    });
  }

  /// Says a quick-chat line or emote ([id] from QuickChat) to the table.
  Future<void> say(String code, String id) async {
    await signIn();
    return store.transact(code, (room, write) {
      if (room == null || !room.has(_me) || room.status == RoomStatus.lobby) return;
      room.say[_me] = '$id@${now()}';
      write(room);
    });
  }

  // ---- The match ------------------------------------------------------------------------------

  /// Sends this player's move. Returns why it was refused, or null once it is in.
  Future<String?> play(String code, Action a) async {
    await signIn();
    return store.transact(code, (room, write) {
      if (room == null) return 'That room is gone.';
      if (room.status != RoomStatus.playing) return 'The match is not running.';
      final seat = room.seatOf(_me);
      if (seat < 0 || a.player != seat) return 'That is not your seat.';
      final g = room.replay();
      final error = g.validate(a);
      if (error != null) return error;
      final t = now();
      if (t > room.clock!.deadline + timeGrace.inMilliseconds) return 'Time is up: your turn is being finished for you.';
      room.addMove(g, a, t);
      room.seen[_me] = t;
      room.updatedAt = t;
      write(room);
      return null;
    });
  }

  /// Does what nobody's device would otherwise do: starts a Quick Match that has waited long
  /// enough, frees stale lobby seats, plays bot seats and seats whose time ran out. Every
  /// device in the room calls this regularly; one is in charge (see [inCharge]), and the
  /// others step in only if it goes quiet. Returns whether it changed the room.
  Future<bool> tend(
    String code, {
    Duration botDelay = const Duration(milliseconds: 800),
    Duration afterRoll = Duration.zero,
  }) async {
    await signIn();
    return store.transact(code, (room, write) {
      if (room == null || !room.has(_me)) return false;
      final t = now();
      if (!inCharge(room, t)) return false;
      switch (room.status) {
        case RoomStatus.lobby:
          room.seen[_me] = t;
          var changed = room.dropStale(t);
          // (freeing seats and starting are separate writes, as the database rules want)
          if (!changed && room.quickReady(t)) {
            // Three or more people play as they are; fewer get bots in every empty seat.
            if (room.seats.length < Rules.minPlayers) room.fillWithBots();
            room.start(_newSeed(), t);
            changed = true;
          }
          if (!changed || !room.has(_me)) return false;
        case RoomStatus.playing:
          final g = room.replay();
          final clock = room.clock!;
          final actor = g.actor;
          final timedOut = t > clock.deadline;
          final botTurn = room.seats[actor].bot || clock.away.contains(actor);
          if (!botTurn && !timedOut) return false;
          // Bots wait longer after a roll, so everyone sees the dice and the harvest.
          var wait = g.history.lastOrNull is Roll && afterRoll > botDelay ? afterRoll : botDelay;
          // and longer still after a disaster, while it plays out on everyone's board
          final struck = g.justStruck;
          if (struck != null && botDelay > Duration.zero && disasterPause(struck.kind) > wait) wait = disasterPause(struck.kind);
          if (t - room.updatedAt < wait.inMilliseconds) return false;
          // A bot seat, or a person away, is played in full; a person whose time ran out
          // only has their turn finished, so nothing in their hand is spent for them.
          final full = botTurn || room.isAway(actor, t);
          var a = full ? Bot(actor).decide(g) : Bot(actor).finish(g);
          // Never let a refused bot move stall the room: fall back to the least the turn needs.
          if (g.validate(a) != null) a = Bot(actor).finish(g);
          if (g.validate(a) != null) return false;
          // (a device finishing its own person's turn sends it as their own move)
          final own = room.seats[actor].uid == _me;
          room.addMove(g, a, t, kind: own ? ownMove : (full ? botMove : timeoutMove));
        case RoomStatus.over:
          return false;
      }
      room.seen[_me] = t;
      room.updatedAt = t;
      write(_withHost(room));
      return true;
    });
  }

  /// Whether this device should tend the room now: the first person at the table who is
  /// still here does; anyone does once the room has been quiet for a while.
  bool inCharge(Room room, int t) {
    for (var i = 0; i < room.seats.length; i++) {
      final s = room.seats[i];
      if (s.bot) continue;
      final last = room.seen[s.uid] ?? 0;
      final fresh = t - last < (room.status == RoomStatus.lobby ? lobbyStaleAfter : matchHeartbeat * 2).inMilliseconds;
      if (fresh) return s.uid == _me || t - room.updatedAt > 6000;
    }
    return true;
  }
}
