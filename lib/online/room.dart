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
    this.deadline = 0,
    Map<String, int>? seen,
    Map<String, String>? say,
    this.winner = -1,
    int? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt,
       actions = actions ?? [],
       movers = movers ?? [],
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

  /// When the player to move runs out of time.
  int deadline;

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

  /// The match as it stands: every move replayed. A move the engine refuses, or one sent for
  /// a seat other than its mover, is skipped by every device alike, so all stay in step.
  Game replay() {
    final g = Game(config);
    for (var i = 0; i < actions.length; i++) {
      applyMove(g, i);
    }
    return g;
  }

  /// Applies move [i] to [g] if it is valid; returns whether it was.
  bool applyMove(Game g, int i) {
    final Action a;
    try {
      a = Action.fromJson((jsonDecode(actions[i]) as Map).cast<String, dynamic>());
    } on Object {
      return false;
    }
    if (i >= movers.length || a.player != movers[i] || g.validate(a) != null) return false;
    g.apply(a);
    return true;
  }

  /// Seats the match for play: a fresh seed, an empty move list and the first deadline.
  void start(int seed, int now) {
    this.seed = seed;
    status = RoomStatus.playing;
    actions.clear();
    movers.clear();
    deadline = now + turnTime.inMilliseconds;
  }

  /// Adds [a] to the moves (already checked against [g], which it is then applied to).
  void addMove(Game g, Action a, int now) {
    final before = g.actor;
    final discarder = g.discarding.firstOrNull;
    g.apply(a);
    actions.add(jsonEncode(a.toJson()));
    movers.add(a.player);
    if (g.isOver) {
      status = RoomStatus.over;
      winner = g.winner ?? -1;
    } else if (g.discarding.isNotEmpty && g.discarding.first != discarder) {
      deadline = now + discardTime.inMilliseconds;
    } else if (g.actor != before || (discarder != null && g.discarding.isEmpty)) {
      // (after the discards the roller gets a full turn's time back)
      deadline = now + turnTime.inMilliseconds;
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
