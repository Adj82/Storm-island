/// An online room: who sits where, and the match's moves. Pure Dart, no Firebase, so the
/// same rules run in tests (with an in-memory store) and in the app (with Firestore).
///
/// A room is one Firestore document, `rooms/{code}`. Every device replays the match from
/// its seed, names and moves with the rules engine, so the document only ever holds those.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../isles/isles.dart';

enum RoomStatus { lobby, playing, over }

/// How long a player has for each turn (and to answer a trade offer) before a bot moves for them.
const turnTime = Duration(seconds: 90);

/// How long someone has to pick their discards after a 7 before they are picked at random.
const discardTime = Duration(seconds: 30);

/// A player not seen for this long is played by a bot until they come back.
const awayAfter = Duration(minutes: 3);

/// How long after the turn timer hits zero a person's own move is still taken (clocks differ a little).
const timeGrace = Duration(seconds: 2);

/// Devices report they are still here this often: often in a lobby, rarely in a match
/// (every move also counts), to stay well inside Firebase's free daily write allowance.
const lobbyHeartbeat = Duration(seconds: 10);
const matchHeartbeat = Duration(seconds: 60);

/// In a lobby, a seat whose device has not reported for this long is freed.
const lobbyStaleAfter = Duration(seconds: 35);

/// Quick Match: start with 3 people after this long, and fill empty seats with bots after this long.
const quickStartWithThree = Duration(seconds: 45);
const quickFillWithBots = Duration(seconds: 60);

/// Room codes avoid letters and digits that look alike (0/O, 1/I/L).
const _codeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const codeLength = 6;

String newRoomCode(math.Random random) => String.fromCharCodes([
  for (var i = 0; i < codeLength; i++) _codeAlphabet.codeUnitAt(random.nextInt(_codeAlphabet.length)),
]);

/// Cleans up what a person typed as a code: upper case, no spaces or dashes.
String normalizeCode(String typed) => typed.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

bool looksLikeCode(String code) => code.length == codeLength && code.split('').every(_codeAlphabet.contains);

/// Who sent a move (see [Room.proxy]).
const ownMove = 0, timeoutMove = 1, botMove = 2;

/// The longest a move may be, and the most moves a room holds (so a room stays far below
/// Firestore's 1 MB document limit). Kept in step with firestore.rules.
const maxMoveLength = 200;
const maxMoves = 3000;

/// The turn clock, worked out from the moves alone, so every device agrees on it.
class MatchClock {
  MatchClock(this.deadline);

  /// When the player to move runs out of time.
  int deadline;

  /// Seats whose time ran out while they were away: the bot plays their turns at once
  /// until they move again themselves.
  final Set<int> away = {};

  /// Moves the clock on for a move by [player] at [t], now applied to [g] ([actorBefore] and
  /// [discarderBefore] are from just before it).
  void after(Game g, int player, int t, int kind, {required int actorBefore, required int? discarderBefore}) {
    if (kind == ownMove) away.remove(player);
    if (g.isOver) return;
    if (g.discarding.isNotEmpty && g.discarding.first != discarderBefore) {
      deadline = t + discardTime.inMilliseconds;
    } else if (g.actor != actorBefore || (discarderBefore != null && g.discarding.isEmpty)) {
      // (after the discards the roller gets a full turn's time back)
      deadline = t + turnTime.inMilliseconds;
    }
  }
}

const botNames = ['Bot Coral', 'Bot Gale', 'Bot Ember', 'Bot Reef'];

/// One seat. A bot seat has an empty [uid].
class RoomSeat {
  const RoomSeat({required this.uid, required this.name, this.bot = false});
  const RoomSeat.bot(this.name) : uid = '', bot = true;

  final String uid;
  final String name;
  final bool bot;
}

class Room {
  Room({
    required this.code,
    required this.isPrivate,
    required this.host,
    required this.status,
    required this.size,
    required this.seats,
    required this.createdAt,
    this.seed = 0,
    List<String>? actions,
    List<int>? movers,
    List<int>? at,
    List<int>? proxy,
    this.startedAt = 0,
    this.deadline = 0,
    Map<String, int>? seen,
    Map<String, String>? say,
    this.winner = -1,
    int? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt,
       actions = actions ?? [],
       movers = movers ?? [],
       at = at ?? [],
       proxy = proxy ?? [],
       seen = seen ?? {},
       say = say ?? {};

  /// A new room with its creator in the first seat.
  factory Room.create({
    required String code,
    required bool isPrivate,
    required String uid,
    required String name,
    required int now,
    int size = Rules.maxPlayers,
  }) => Room(
    code: code,
    isPrivate: isPrivate,
    host: uid,
    status: RoomStatus.lobby,
    size: size,
    seats: [RoomSeat(uid: uid, name: name)],
    createdAt: now,
    seen: {uid: now},
  );

  factory Room.fromMap(Map<String, dynamic> m) {
    final uids = [for (final u in m['seatUids'] as List<dynamic>) u as String];
    final names = [for (final n in m['names'] as List<dynamic>) n as String];
    final bots = [for (final b in m['bots'] as List<dynamic>) b as bool];
    return Room(
      code: m['code'] as String,
      isPrivate: m['private'] as bool,
      host: m['host'] as String,
      status: RoomStatus.values.byName(m['status'] as String),
      size: (m['size'] as num).toInt(),
      seats: [for (var i = 0; i < uids.length; i++) RoomSeat(uid: uids[i], name: names[i], bot: bots[i])],
      createdAt: (m['createdAt'] as num).toInt(),
      seed: (m['seed'] as num?)?.toInt() ?? 0,
      actions: [for (final a in (m['actions'] as List<dynamic>? ?? const [])) a as String],
      movers: [for (final p in (m['movers'] as List<dynamic>? ?? const [])) (p as num).toInt()],
      at: [for (final t in (m['at'] as List<dynamic>? ?? const [])) (t as num).toInt()],
      proxy: [for (final k in (m['proxy'] as List<dynamic>? ?? const [])) (k as num).toInt()],
      startedAt: (m['startedAt'] as num?)?.toInt() ?? 0,
      deadline: (m['deadline'] as num?)?.toInt() ?? 0,
      seen: {
        for (final MapEntry(:key, :value) in ((m['seen'] as Map?) ?? const {}).entries)
          key as String: (value as num).toInt(),
      },
      say: {
        for (final MapEntry(:key, :value) in ((m['say'] as Map?) ?? const {}).entries)
          if (value is String) key as String: value,
      },
      winner: (m['winner'] as num?)?.toInt() ?? -1,
      updatedAt: (m['updatedAt'] as num?)?.toInt(),
    );
  }

  final String code;
  final bool isPrivate;

  /// Who created it; in a private room, only they add bots and start.
  final String host;
  RoomStatus status;

  /// How many seats a Quick Match room tries to fill (private rooms start at 3 or 4).
  final int size;
  final List<RoomSeat> seats;

  /// Milliseconds since the epoch, by the clock of the device that wrote them.
  final int createdAt;
  int seed;

  /// Each move as the JSON of an [Action], and the seat that sent it.
  final List<String> actions;
  final List<int> movers;

  /// For each move: when it was sent (by the sender's clock) and who sent it: [ownMove] when
  /// the seat's own person did, [timeoutMove] or [botMove] when another device played it for
  /// the seat. Every device checks a move played for someone else against what the bot would
  /// play, so a player cannot steer a bot seat or a person whose time ran out.
  final List<int> at;
  final List<int> proxy;

  /// When the match started (by the starting device's clock); the first turn's time counts from it.
  int startedAt;

  /// When the player to move runs out of time, as last written. Only shown and checked as a
  /// hint: devices work the real deadline out from the moves themselves (see [MatchClock]),
  /// so moves the engine refuses cannot keep a turn going.
  int deadline;

  /// The clock as of the last [replay] (or [applyMove] with it); [addMove] moves it on.
  MatchClock? clock;

  /// When each person's device last reported in.
  final Map<String, int> seen;

  /// What each person last said at the table: a quick-chat line or emote, as "id@time"
  /// (see QuickChat). Only ever written by its owner.
  final Map<String, String> say;
  int winner;

  /// When the room last changed, by the writer's clock.
  int updatedAt;

  Room copy() => Room.fromMap(toMap());

  Map<String, Object?> toMap() => {
    'code': code,
    'private': isPrivate,
    'host': host,
    'status': status.name,
    'size': size,
    'seatUids': [for (final s in seats) s.uid],
    'names': [for (final s in seats) s.name],
    'bots': [for (final s in seats) s.bot],
    'members': [
      for (final s in seats)
        if (!s.bot) s.uid,
    ],
    'createdAt': createdAt,
    'seed': seed,
    'actions': [...actions],
    'movers': [...movers],
    'at': [...at],
    'proxy': [...proxy],
    'startedAt': startedAt,
    'deadline': deadline,
    'seen': {...seen},
    // only once someone has spoken, so rooms stay as they were for older rules
    if (say.isNotEmpty) 'say': {...say},
    'winner': winner,
    'updatedAt': updatedAt,
  };

  // ---- Seats -------------------------------------------------------------------------------

  int seatOf(String uid) => seats.indexWhere((s) => !s.bot && s.uid == uid);
  bool has(String uid) => seatOf(uid) >= 0;
  int get humans => seats.where((s) => !s.bot).length;
  bool get full => seats.length >= Rules.maxPlayers || (!isPrivate && seats.length >= size);

  bool isAway(int seat, int now) {
    final s = seats[seat];
    if (s.bot) return false;
    final last = seen[s.uid];
    return last == null || now - last > awayAfter.inMilliseconds;
  }

  /// A seat that a bot plays right now: a bot seat, or a person who has been away too long.
  bool botPlays(int seat, int now) => seats[seat].bot || isAway(seat, now);

  String freeBotName() => botNames.firstWhere((n) => seats.every((s) => s.name != n), orElse: () => 'Bot');

  /// A name that is not taken yet at this table ("Asha", "Asha 2", ...).
  String uniqueName(String wanted) {
    final base = wanted.trim().isEmpty ? 'Player' : wanted.trim();
    var name = base;
    for (var i = 2; seats.any((s) => s.name == name); i++) {
      name = '$base $i';
    }
    return name;
  }

  // ---- The match ---------------------------------------------------------------------------

  GameConfig get config => GameConfig(seed: seed, names: [for (final s in seats) s.name]);

  /// The match as it stands: every move replayed. A move the engine refuses, one sent for
  /// a seat other than its mover, or a move played for someone else that is not what the
  /// bot would play (or came before their time ran out) is skipped by every device alike,
  /// so all stay in step. Also sets [clock].
  Game replay() {
    final g = Game(config);
    final c = clock = MatchClock(startedAt + turnTime.inMilliseconds);
    for (var i = 0; i < actions.length; i++) {
      applyMove(g, i, c);
    }
    return g;
  }

  /// Applies move [i] to [g] if it is valid, moving [c] on; returns whether it was.
  bool applyMove(Game g, int i, MatchClock c) {
    final Action a;
    try {
      a = Action.fromJson((jsonDecode(actions[i]) as Map).cast<String, dynamic>());
    } on Object {
      return false;
    }
    if (i >= movers.length || a.player != movers[i] || g.validate(a) != null) return false;
    // Rooms made before moves carried a sender and a time are taken as they are.
    final kind = i < proxy.length ? proxy[i] : ownMove;
    final t = i < at.length ? at[i] : c.deadline;
    if (kind != ownMove && !_botMoveOk(g, a, kind, t, c)) return false;
    _advance(g, a, t, kind, c);
    return true;
  }

  /// Whether [a], played for seat `a.player` by someone else at [t], is what the bot would
  /// play there: the least the turn needs once their time is up ([timeoutMove]), or the
  /// bot's full move ([botMove]) for a bot seat, a person marked away, or once time is up.
  bool _botMoveOk(Game g, Action a, int kind, int t, MatchClock c) {
    String js(Action x) => jsonEncode(x.toJson());
    final sent = js(a);
    final bot = Bot(a.player);
    final late = t > c.deadline;
    if (kind == timeoutMove) return late && sent == js(bot.finish(g));
    if (kind != botMove) return false;
    if (!(seats[a.player].bot || c.away.contains(a.player) || late)) return false;
    final d = bot.decide(g);
    if (sent == js(d)) return true;
    return g.validate(d) != null && sent == js(bot.finish(g));
  }

  /// Applies [a] (already checked) and moves the clock on, the same way on every device.
  void _advance(Game g, Action a, int t, int kind, MatchClock c) {
    final before = g.actor;
    final discarder = g.discarding.firstOrNull;
    if (kind == botMove && !seats[a.player].bot && t > c.deadline) c.away.add(a.player);
    g.apply(a);
    c.after(g, a.player, t, kind, actorBefore: before, discarderBefore: discarder);
  }

  /// Seats the match for play: a fresh seed, an empty move list and the first deadline.
  void start(int seed, int now) {
    this.seed = seed;
    status = RoomStatus.playing;
    actions.clear();
    movers.clear();
    at.clear();
    proxy.clear();
    startedAt = now;
    deadline = now + turnTime.inMilliseconds;
    clock = MatchClock(deadline);
  }

  /// Adds [a] to the moves (already checked against [g], which it is then applied to, after
  /// [replay] set [clock]). [kind] says who sends it: [ownMove], [timeoutMove] or [botMove].
  void addMove(Game g, Action a, int now, {int kind = ownMove}) {
    final c = clock ??= MatchClock(startedAt + turnTime.inMilliseconds);
    _advance(g, a, now, kind, c);
    actions.add(jsonEncode(a.toJson()));
    movers.add(a.player);
    at.add(now);
    proxy.add(kind);
    deadline = c.deadline;
    if (g.isOver) {
      status = RoomStatus.over;
      winner = g.winner ?? -1;
    } else if (actions.length >= maxMoves) {
      // A room full of moves (only a flood of refused ones gets here) ends with no winner.
      status = RoomStatus.over;
      winner = -1;
    }
  }

  // ---- Lobby -------------------------------------------------------------------------------

  /// Frees lobby seats whose devices stopped reporting; returns whether any were.
  bool dropStale(int now) {
    if (status != RoomStatus.lobby) return false;
    final before = seats.length;
    seats.removeWhere((s) => !s.bot && now - (seen[s.uid] ?? 0) > lobbyStaleAfter.inMilliseconds);
    seen.removeWhere((uid, _) => !has(uid));
    return seats.length != before;
  }

  /// For a Quick Match room: whether it should start now, filling seats with bots first if it has waited long enough.
  bool quickReady(int now) {
    if (isPrivate || status != RoomStatus.lobby || seats.isEmpty) return false;
    final waited = now - createdAt;
    if (seats.length >= size) return true;
    if (seats.length >= Rules.minPlayers && waited >= quickStartWithThree.inMilliseconds) return true;
    return waited >= quickFillWithBots.inMilliseconds;
  }

  /// Fills seats up to [Rules.minPlayers] with bots (Quick Match fills to [size]).
  void fillWithBots({int? upTo}) {
    final target = upTo ?? (isPrivate ? Rules.minPlayers : size);
    while (seats.length < target) {
      seats.add(RoomSeat.bot(freeBotName()));
    }
  }

  bool get canStart =>
      status == RoomStatus.lobby && seats.length >= Rules.minPlayers && seats.length <= Rules.maxPlayers;
}
