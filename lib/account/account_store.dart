/// Where accounts are kept. The app uses Firestore and Firebase Auth
/// ([FirestoreAccountStore] in firestore_account_store.dart); tests use [MemoryAccountStore].
library;

import 'dart:async';
import 'dart:math' as math;

import 'account.dart';

abstract class AccountStore {
  /// Who is signed in now (null when nobody is, not even as a guest).
  AuthUser? get currentUser;

  /// [currentUser] as it changes.
  Stream<AuthUser?> userChanges();

  /// Signs in with Google. A guest's account is upgraded in place where possible, so their
  /// seat in an open room stays theirs.
  Future<AuthUser> signInWithGoogle();

  Future<void> signOut();

  // ---- Profiles ---------------------------------------------------------------------------------

  Future<Profile?> profile(String uid);
  Stream<Profile?> watchProfile(String uid);

  /// The profiles of [uids] (missing ones left out), kept up to date.
  Stream<List<Profile>> watchProfiles(List<String> uids);

  /// Profiles whose username starts with [prefix] (at most 20).
  Future<List<Profile>> searchUsernames(String prefix);

  /// Writes [p]. When its username changed from [oldUsername] (or is new) the name is claimed
  /// at the same time; throws [AccountError] if someone else has it.
  Future<void> saveProfile(Profile p, {String? oldUsername});

  /// Updates only the profile's last-seen time.
  Future<void> touch(String uid, int now);

  /// Records that the player agreed to [version] of the Terms and Privacy Policy at [at].
  Future<void> recordConsent(String uid, String version, int at);

  /// Counts a finished online match once per room; returns false if it was already counted.
  Future<bool> recordMatch(String uid, MatchRecord match);

  /// The latest online matches on [uid]'s record, newest first (at most 20).
  Stream<List<MatchRecord>> watchHistory(String uid);

  // ---- Friends ----------------------------------------------------------------------------------

  Stream<List<String>> watchFriendIds(String uid);
  Future<bool> areFriends(String a, String b);
  Stream<List<FriendRequest>> watchRequestsTo(String uid);
  Stream<List<FriendRequest>> watchRequestsFrom(String uid);
  Future<FriendRequest?> request(String from, String to);
  Future<void> sendRequest(FriendRequest r);

  /// The receiver accepts [r]: both become friends and the request goes, all at once.
  Future<void> acceptRequest(FriendRequest r, int now);
  Future<void> deleteRequest(String from, String to);
  Future<void> removeFriend(String me, String other);

  // ---- Invites ----------------------------------------------------------------------------------

  Future<void> sendInvite(GameInvite i);
  Stream<List<GameInvite>> watchInvitesTo(String uid);
  Future<void> deleteInvite(String from, String to);

  /// Removes everything this account wrote, then the sign-in itself.
  Future<void> deleteAccount(String uid);
}

/// Accounts in memory, for tests and for trying the screens without Firebase.
class MemoryAccountStore implements AccountStore {
  MemoryAccountStore({this.googleUser}) : _d = _MemoryData();
  MemoryAccountStore._(this._d);

  /// Another device using the same accounts, with its own sign-in.
  MemoryAccountStore device({AuthUser? googleUser}) => MemoryAccountStore._(_d)..googleUser = googleUser;

  final _MemoryData _d;

  /// Who "signs in with Google" next on this device.
  AuthUser? googleUser;

  AuthUser? _user;
  final _users = StreamController<AuthUser?>.broadcast();

  Map<String, Profile> get profiles => _d.profiles;
  Map<String, String> get usernames => _d.usernames;
  Map<String, Map<String, int>> get friends => _d.friends;
  Map<String, FriendRequest> get requests => _d.requests;
  Map<String, GameInvite> get invites => _d.invites;
  Map<String, Map<String, MatchRecord>> get matches => _d.matches;

  void _poke() => _d.changed.add(null);

  /// Switches who is signed in on this device.
  void actAs(AuthUser? u) {
    _user = u;
    _users.add(u);
  }

  Stream<T> _live<T>(T Function() read) async* {
    yield read();
    await for (final _ in _d.changed.stream) {
      yield read();
    }
  }

  @override
  AuthUser? get currentUser => _user;

  @override
  Stream<AuthUser?> userChanges() async* {
    yield _user;
    yield* _users.stream;
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    final g = googleUser;
    if (g == null) throw const AccountError('Sign-in was cancelled.');
    actAs(g);
    return g;
  }

  @override
  Future<void> signOut() async => actAs(null);

  @override
  Future<Profile?> profile(String uid) async => profiles[uid]?.copy();

  /// Makes profile reads fail, as Firestore does when the rules refuse them.
  Object? failReads;

  @override
  Stream<Profile?> watchProfile(String uid) {
    final fail = failReads;
    return fail != null ? Stream.error(fail) : _live(() => profiles[uid]?.copy());
  }

  @override
  Stream<List<Profile>> watchProfiles(List<String> uids) => _live(() => [for (final u in uids) ?profiles[u]?.copy()]);

  @override
  Future<List<Profile>> searchUsernames(String prefix) async =>
      (profiles.values.where((p) => p.username.startsWith(prefix)).map((p) => p.copy()).toList()
            ..sort((a, b) => a.username.compareTo(b.username)))
          .take(20)
          .toList();

  @override
  Future<void> saveProfile(Profile p, {String? oldUsername}) async {
    final owner = usernames[p.username];
    if (owner != null && owner != p.uid) throw const AccountError('That username is taken.');
    if (oldUsername != null && oldUsername != p.username && usernames[oldUsername] == p.uid) {
      usernames.remove(oldUsername);
    }
    usernames[p.username] = p.uid;
    profiles[p.uid] = p.copy();
    _poke();
  }

  @override
  Future<void> touch(String uid, int now) async {
    profiles[uid]?.lastSeen = now;
    _poke();
  }

  @override
  Future<void> recordConsent(String uid, String version, int at) async {
    profiles[uid]
      ?..termsVersion = version
      ..termsAt = at;
    _poke();
  }

  @override
  Future<bool> recordMatch(String uid, MatchRecord match) async {
    final seen = matches.putIfAbsent(uid, () => {});
    if (seen.containsKey(match.room)) return false;
    seen[match.room] = match;
    final p = profiles[uid];
    if (p != null) {
      p.played++;
      if (match.won) p.won++;
    }
    _poke();
    return true;
  }

  @override
  Stream<List<MatchRecord>> watchHistory(String uid) => _live(
    () => (matches[uid]?.values.toList() ?? <MatchRecord>[])
      ..sort((a, b) => b.at - a.at)
      ..length = math.min(20, matches[uid]?.length ?? 0),
  );

  @override
  Stream<List<String>> watchFriendIds(String uid) => _live(() => (friends[uid]?.keys.toList() ?? [])..sort());

  @override
  Future<bool> areFriends(String a, String b) async => friends[a]?.containsKey(b) ?? false;

  @override
  Stream<List<FriendRequest>> watchRequestsTo(String uid) =>
      _live(() => requests.values.where((r) => r.to == uid).toList()..sort((a, b) => b.createdAt - a.createdAt));

  @override
  Stream<List<FriendRequest>> watchRequestsFrom(String uid) =>
      _live(() => requests.values.where((r) => r.from == uid).toList()..sort((a, b) => b.createdAt - a.createdAt));

  @override
  Future<FriendRequest?> request(String from, String to) async => requests[requestId(from, to)];

  @override
  Future<void> sendRequest(FriendRequest r) async {
    requests[r.id] = r;
    _poke();
  }

  @override
  Future<void> acceptRequest(FriendRequest r, int now) async {
    if (!requests.containsKey(r.id)) throw const AccountError('That request was withdrawn.');
    friends.putIfAbsent(r.to, () => {})[r.from] = now;
    friends.putIfAbsent(r.from, () => {})[r.to] = now;
    requests.remove(r.id);
    _poke();
  }

  @override
  Future<void> deleteRequest(String from, String to) async {
    requests.remove(requestId(from, to));
    _poke();
  }

  @override
  Future<void> removeFriend(String me, String other) async {
    friends[me]?.remove(other);
    friends[other]?.remove(me);
    _poke();
  }

  @override
  Future<void> sendInvite(GameInvite i) async {
    invites[i.id] = i;
    _poke();
  }

  @override
  Stream<List<GameInvite>> watchInvitesTo(String uid) =>
      _live(() => invites.values.where((i) => i.to == uid).toList()..sort((a, b) => b.createdAt - a.createdAt));

  @override
  Future<void> deleteInvite(String from, String to) async {
    invites.remove(requestId(from, to));
    _poke();
  }

  @override
  Future<void> deleteAccount(String uid) async {
    for (final f in friends[uid]?.keys.toList() ?? const <String>[]) {
      friends[f]?.remove(uid);
    }
    friends.remove(uid);
    requests.removeWhere((_, r) => r.from == uid || r.to == uid);
    invites.removeWhere((_, i) => i.from == uid || i.to == uid);
    usernames.removeWhere((_, owner) => owner == uid);
    profiles.remove(uid);
    matches.remove(uid);
    _poke();
    actAs(null);
  }
}

class _MemoryData {
  final changed = StreamController<void>.broadcast();
  final profiles = <String, Profile>{};
  final usernames = <String, String>{};
  final friends = <String, Map<String, int>>{};
  final requests = <String, FriendRequest>{};
  final invites = <String, GameInvite>{};
  final matches = <String, Map<String, MatchRecord>>{};
}
