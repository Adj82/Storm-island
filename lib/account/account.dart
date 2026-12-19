/// Player accounts: a profile with a unique username, friends, friend requests and match
/// invites. Kept in Firestore (see firestore.rules); tests use [MemoryAccountStore].
library;

/// A refusal the person should see, such as "That username is taken."
class AccountError implements Exception {
  const AccountError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Who is signed in. Guests (anonymous) can play online but have no profile or friends.
class AuthUser {
  const AuthUser({required this.uid, required this.guest, this.name, this.photo, this.email});
  final String uid;
  final bool guest;
  final String? name;
  final String? photo;
  final String? email;
}

/// What other players can see about someone: `profiles/{uid}`.
class Profile {
  Profile({
    required this.uid,
    required this.name,
    required this.username,
    this.photo = '',
    this.emblem = '',
    this.played = 0,
    this.won = 0,
    this.lastSeen = 0,
    this.createdAt = 0,
    this.termsVersion = '',
    this.termsAt = 0,
  });

  final String uid;
  String name;
  String username;
  String photo;

  /// The chosen emblem (see [emblems]); empty for the Google photo.
  String emblem;
  int played;
  int won;
  int lastSeen;
  int createdAt;

  /// The version of the Terms and Privacy Policy (lib/core/legal.dart) this player agreed to,
  /// and when: the record of their consent.
  String termsVersion;
  int termsAt;

  /// Seen in the last few minutes, so likely still in the game.
  bool onlineAt(int now) => now - lastSeen < onlineWindow.inMilliseconds;

  factory Profile.fromMap(String uid, Map<String, dynamic> m) => Profile(
    uid: uid,
    name: (m['name'] as String?) ?? 'Player',
    username: (m['username'] as String?) ?? '',
    photo: (m['photo'] as String?) ?? '',
    emblem: (m['emblem'] as String?) ?? '',
    played: (m['played'] as num?)?.toInt() ?? 0,
    won: (m['won'] as num?)?.toInt() ?? 0,
    lastSeen: (m['lastSeen'] as num?)?.toInt() ?? 0,
    createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
    termsVersion: (m['termsVersion'] as String?) ?? '',
    termsAt: (m['termsAt'] as num?)?.toInt() ?? 0,
  );

  Map<String, Object?> toMap() => {
    'name': name,
    'username': username,
    'photo': photo,
    'emblem': emblem,
    'played': played,
    'won': won,
    'lastSeen': lastSeen,
    'createdAt': createdAt,
    'termsVersion': termsVersion,
    'termsAt': termsAt,
  };

  Profile copy() => Profile.fromMap(uid, toMap().cast<String, dynamic>());

  Rank get rank => Rank.of(won);
}

/// A title earned by winning online matches.
class Rank {
  const Rank(this.title, this.wins, this.next);
  final String title;

  /// Wins needed for this title.
  final int wins;

  /// The next title, or null at the top.
  final Rank? next;

  static const _top = Rank('Storm Lord', 60, null);
  static const _admiral = Rank('Admiral', 30, _top);
  static const _commodore = Rank('Commodore', 15, _admiral);
  static const _captain = Rank('Captain', 7, _commodore);
  static const _navigator = Rank('Navigator', 3, _captain);
  static const _deckhand = Rank('Deckhand', 1, _navigator);
  static const castaway = Rank('Castaway', 0, _deckhand);

  static Rank of(int wins) {
    var r = castaway;
    while (r.next != null && wins >= r.next!.wins) {
      r = r.next!;
    }
    return r;
  }

  /// How far [wins] is from this title to the next, 0..1 (1 at the top).
  double progress(int wins) {
    final n = next;
    if (n == null) return 1;
    return ((wins - this.wins) / (n.wins - this.wins)).clamp(0.0, 1.0);
  }
}

/// An online match on someone's record: `users/{uid}/matches/{room}`.
class MatchRecord {
  const MatchRecord({
    required this.room,
    required this.won,
    required this.at,
    this.players = const [],
    this.others = const [],
  });

  final String room;
  final bool won;
  final int at;

  /// Everyone's name at the table, in seat order.
  final List<String> players;

  /// The other people (not bots) at the table, by uid.
  final List<String> others;

  factory MatchRecord.fromMap(String room, Map<String, dynamic> m) => MatchRecord(
    room: room,
    won: m['won'] == true,
    at: (m['at'] as num?)?.toInt() ?? 0,
    players: [for (final p in (m['players'] as List?) ?? const []) '$p'],
    others: [for (final p in (m['with'] as List?) ?? const []) '$p'],
  );

  Map<String, Object?> toMap() => {'won': won, 'at': at, 'players': players, 'with': others};
}

/// Emblems a player can show instead of their photo (drawn in account_screen.dart).
const emblemIds = ['anchor', 'volcano', 'wave', 'bolt', 'castle', 'ship', 'compass', 'flame'];

/// A friend request: `friendRequests/{from}_{to}`. The sender's name is copied in, so the
/// receiver sees who it is from without reading their profile.
class FriendRequest {
  const FriendRequest({
    required this.from,
    required this.to,
    required this.fromName,
    required this.fromUsername,
    this.fromPhoto = '',
    required this.toName,
    required this.toUsername,
    required this.createdAt,
  });

  final String from, to, fromName, fromUsername, fromPhoto, toName, toUsername;
  final int createdAt;

  String get id => requestId(from, to);

  factory FriendRequest.fromMap(Map<String, dynamic> m) => FriendRequest(
    from: m['from'] as String,
    to: m['to'] as String,
    fromName: (m['fromName'] as String?) ?? 'Player',
    fromUsername: (m['fromUsername'] as String?) ?? '',
    fromPhoto: (m['fromPhoto'] as String?) ?? '',
    toName: (m['toName'] as String?) ?? 'Player',
    toUsername: (m['toUsername'] as String?) ?? '',
    createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
  );

  Map<String, Object?> toMap() => {
    'from': from,
    'to': to,
    'fromName': fromName,
    'fromUsername': fromUsername,
    'fromPhoto': fromPhoto,
    'toName': toName,
    'toUsername': toUsername,
    'createdAt': createdAt,
  };
}

/// An invite to a friend's private room: `invites/{from}_{to}` (a newer one replaces it).
class GameInvite {
  const GameInvite({
    required this.from,
    required this.to,
    required this.fromName,
    required this.room,
    required this.createdAt,
  });

  final String from, to, fromName, room;
  final int createdAt;

  String get id => requestId(from, to);

  bool freshAt(int now) => now - createdAt < inviteLifetime.inMilliseconds;

  factory GameInvite.fromMap(Map<String, dynamic> m) => GameInvite(
    from: m['from'] as String,
    to: m['to'] as String,
    fromName: (m['fromName'] as String?) ?? 'A friend',
    room: (m['room'] as String?) ?? '',
    createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
  );

  Map<String, Object?> toMap() => {'from': from, 'to': to, 'fromName': fromName, 'room': room, 'createdAt': createdAt};
}

String requestId(String from, String to) => '${from}_$to';

/// Someone counts as online if their game said so within this time.
const onlineWindow = Duration(minutes: 3);

/// How often an open game tells the server its player is still here.
const presenceEvery = Duration(minutes: 1);

/// Invites older than this are not shown.
const inviteLifetime = Duration(minutes: 30);

/// Usernames: 3 to 16 lowercase letters, digits or underscores.
final usernamePattern = RegExp(r'^[a-z0-9_]{3,16}$');

/// Why [name] cannot be a username, or null when it can.
String? usernameProblem(String name) {
  if (name.length < 3) return 'At least 3 characters.';
  if (name.length > 16) return 'At most 16 characters.';
  if (!usernamePattern.hasMatch(name)) return 'Only lowercase letters, numbers and _.';
  return null;
}

/// A username to suggest from a display name, such as "adhiraj_jain".
String suggestUsername(String name, int salt) {
  var base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  if (base.length > 11) base = base.substring(0, 11);
  if (base.length < 3) base = 'captain';
  return '${base}_${(salt % 9000) + 1000}';
}

/// Cleans a typed display name.
String cleanName(String name) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  return n.length > 20 ? n.substring(0, 20).trim() : n;
}
