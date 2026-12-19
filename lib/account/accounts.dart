/// The signed-in player's account, kept live for the screens: their profile, friends,
/// friend requests and match invites. All checks the person should hear about happen here.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/legal.dart';
import '../core/prefs.dart';
import 'account.dart';
import 'account_store.dart';

class Accounts extends ChangeNotifier {
  Accounts(this.store, {int Function()? clock, math.Random? random, this.presence = presenceEvery})
    : now = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
      _random = random ?? math.Random();

  /// The app's accounts once Firebase is up (null until then, and in tests that set none).
  static final current = ValueNotifier<Accounts?>(null);

  final AccountStore store;
  final int Function() now;
  final Duration presence;
  final math.Random _random;

  AuthUser? user;
  Profile? profile;

  /// Whether sign-in has been checked yet (a returning player is restored on start).
  bool authKnown = false;

  /// Whether the profile of the signed-in user has been looked up yet.
  bool profileLoaded = false;

  /// Why the account could not be loaded from the server (null when it could).
  String? problem;

  List<Profile> friends = const [];
  List<FriendRequest> incoming = const [];
  List<FriendRequest> outgoing = const [];
  List<GameInvite> _invites = const [];

  /// The latest online matches on your record, newest first.
  List<MatchRecord> history = const [];

  /// Signed-in people you played with lately who are not your friends yet.
  List<Profile> recent = const [];

  /// Invites still worth answering, newest first.
  List<GameInvite> get invites => [
    for (final i in _invites)
      if (i.freshAt(now())) i,
  ];

  bool get signedIn => user != null && !user!.guest;

  /// Signed in with Google and a username picked: allowed to play.
  bool get ready => signedIn && profile != null;

  /// Signed in, but the player has not agreed to the current Terms and Privacy Policy (an
  /// account from before they were asked, or after they changed): ask before they play.
  bool get needsConsent => ready && profile!.termsVersion != legalVersion;

  /// Signed in with Google but no username picked yet.
  bool get needsProfile => signedIn && profileLoaded && profile == null;

  /// Things waiting for the player: friend requests and invites.
  int get alerts => incoming.length + invites.length;

  String get _me {
    final u = user;
    if (u == null || u.guest) throw const AccountError('Sign in with Google first.');
    return u.uid;
  }

  Profile get _mine {
    final p = profile;
    if (p == null) throw const AccountError('Pick a username first.');
    return p;
  }

  StreamSubscription<AuthUser?>? _userSub;
  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<List<Profile>>? _friendSub;
  StreamSubscription<List<Profile>>? _recentSub;
  List<String> _recentIds = const [];
  Timer? _presence;
  bool _disposed = false;

  void start() {
    _userSub ??= store.userChanges().listen(_onUser);
  }

  void _onUser(AuthUser? u) {
    if (!authKnown) {
      authKnown = true;
      _notify();
    }
    if (u?.uid == user?.uid && u?.guest == user?.guest) return;
    _stopWatching();
    user = u;
    profile = null;
    profileLoaded = false;
    problem = null;
    friends = const [];
    incoming = const [];
    outgoing = const [];
    _invites = const [];
    history = const [];
    recent = const [];
    _recentIds = const [];
    if (u != null && !u.guest) _watch(u.uid);
    _notify();
  }

  /// Shown instead of loading forever when the server refuses or cannot be reached.
  void _failed(Object e) {
    debugPrint('Account data failed to load: $e');
    final text = '$e';
    problem = text.contains('permission-denied') || text.contains('insufficient permissions')
        ? 'The game server refused to load your account. Its security rules may not be deployed yet.'
        : 'Could not load your account. Check your connection and try again.';
    _notify();
  }

  /// Loads the account again after a [problem].
  void retry() {
    final u = user;
    if (u == null || u.guest) return;
    _stopWatching();
    problem = null;
    _watch(u.uid);
    _notify();
  }

  void _watch(String uid) {
    _subs
      ..add(
        store.watchProfile(uid).listen((p) {
          final first = profile == null && p != null;
          profile = p;
          profileLoaded = true;
          problem = null;
          if (p != null && Prefs.name.value != p.name) Prefs.name.value = p.name;
          if (first) unawaited(_touch());
          _notify();
        }, onError: _failed),
      )
      ..add(
        store.watchFriendIds(uid).listen((ids) {
          unawaited(_friendSub?.cancel());
          if (ids.isEmpty) {
            friends = const [];
            _notify();
            return;
          }
          _friendSub = store.watchProfiles(ids).listen((list) {
            friends = list..sort(_byPresence);
            _filterRecent();
            _notify();
          }, onError: _quiet);
        }, onError: _quiet),
      )
      ..add(store.watchRequestsTo(uid).listen((r) => _set(() => incoming = r), onError: _quiet))
      ..add(store.watchRequestsFrom(uid).listen((r) => _set(() => outgoing = r), onError: _quiet))
      ..add(store.watchInvitesTo(uid).listen((i) => _set(() => _invites = i), onError: _quiet))
      ..add(
        store.watchHistory(uid).listen((h) {
          history = h;
          _watchRecent();
          _notify();
        }, onError: _quiet),
      );
    _presence = Timer.periodic(presence, (_) => _touch());
  }

  /// Watches the profiles of the people in [history] (up to 12, newest first).
  void _watchRecent() {
    final me = user?.uid;
    final ids = <String>[];
    for (final m in history) {
      for (final o in m.others) {
        if (o != me && !ids.contains(o)) ids.add(o);
      }
    }
    final top = ids.take(12).toList();
    if (listEquals(top, _recentIds)) return;
    _recentIds = top;
    unawaited(_recentSub?.cancel());
    _recentSub = null;
    if (top.isEmpty) {
      recent = const [];
      return;
    }
    _recentSub = store.watchProfiles(top).listen((list) {
      recent = [for (final id in top) ?list.where((p) => p.uid == id).firstOrNull];
      _filterRecent();
      _notify();
    }, onError: _quiet);
  }

  void _filterRecent() {
    if (recent.any((p) => isFriend(p.uid))) {
      recent = [
        for (final p in recent)
          if (!isFriend(p.uid)) p,
      ];
    }
  }

  void _quiet(Object e) => debugPrint('Account list failed to load: $e');

  int _byPresence(Profile a, Profile b) {
    final t = now();
    final on = (b.onlineAt(t) ? 1 : 0) - (a.onlineAt(t) ? 1 : 0);
    return on != 0 ? on : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  void _set(void Function() change) {
    change();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _touch() async {
    final u = user;
    if (u == null || u.guest || profile == null) return;
    try {
      await store.touch(u.uid, now());
    } on Object catch (e) {
      debugPrint('Presence not saved: $e');
    }
  }

  void _stopWatching() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    unawaited(_friendSub?.cancel());
    _friendSub = null;
    unawaited(_recentSub?.cancel());
    _recentSub = null;
    _presence?.cancel();
    _presence = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stopWatching();
    unawaited(_userSub?.cancel());
    super.dispose();
  }

  // ---- Signing in -------------------------------------------------------------------------------

  Future<void> signInWithGoogle() async {
    final u = await store.signInWithGoogle();
    _onUser(u);
  }

  Future<void> signOut() async {
    await store.signOut();
    _onUser(null);
  }

  /// Removes the account and everything it wrote, for good.
  Future<void> deleteAccount() async {
    final uid = _me;
    await store.deleteAccount(uid);
    _onUser(null);
  }

  /// A username to offer someone who has just signed in.
  String suggestedUsername() => suggestUsername(user?.name ?? Prefs.name.value, _random.nextInt(1 << 30));

  /// The first save: a display name and a username.
  Future<void> createProfile({required String name, required String username}) async {
    final uid = _me;
    final n = cleanName(name);
    if (n.isEmpty) throw const AccountError('Pick a name to show at the table.');
    final u = username.trim().toLowerCase();
    final why = usernameProblem(u);
    if (why != null) throw AccountError(why);
    final t = now();
    // The player ticked "I agree" on the sign-in screen just before; record it with the account.
    final agreed = Prefs.termsAccepted.value == legalVersion;
    final p = Profile(
      uid: uid,
      name: n,
      username: u,
      photo: user?.photo ?? '',
      lastSeen: t,
      createdAt: t,
      termsVersion: agreed ? legalVersion : '',
      termsAt: agreed ? t : 0,
    );
    await store.saveProfile(p);
    profile = p;
    profileLoaded = true;
    Prefs.name.value = n;
    _notify();
  }

  /// Records that the player agrees to the current Terms and Privacy Policy.
  Future<void> agreeToTerms() async {
    final t = now();
    await store.recordConsent(_me, legalVersion, t);
    _mine
      ..termsVersion = legalVersion
      ..termsAt = t;
    Prefs.termsAccepted.value = legalVersion;
    _notify();
  }

  /// Everything the game keeps about the signed-in player, for "Your data" in Settings (the
  /// right to a summary of one's personal data).
  Map<String, Object?> myData() {
    final p = _mine;
    return {
      'account': {'id': p.uid, 'email': user?.email, 'signedInWith': 'Google'},
      'profile': {
        ...p.toMap(),
        'lastSeen': _iso(p.lastSeen),
        'createdAt': _iso(p.createdAt),
        'termsAt': _iso(p.termsAt),
      },
      'friends': [for (final f in friends) '@${f.username}'],
      'friendRequestsToYou': [for (final r in incoming) '@${r.fromUsername}'],
      'friendRequestsYouSent': [for (final r in outgoing) '@${r.toUsername}'],
      'invites': [
        for (final i in invites) {'from': i.fromName, 'room': i.room},
      ],
      'matchHistory': [
        for (final m in history) {'room': m.room, 'won': m.won, 'at': _iso(m.at), 'players': m.players},
      ],
    };
  }

  static String? _iso(int ms) =>
      ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  Future<void> rename(String name) async {
    final p = _mine.copy();
    final n = cleanName(name);
    if (n.isEmpty) throw const AccountError('A name cannot be empty.');
    p.name = n;
    await store.saveProfile(p, oldUsername: p.username);
    profile = p;
    Prefs.name.value = n;
    _notify();
  }

  Future<void> changeUsername(String username) async {
    final p = _mine.copy();
    final u = username.trim().toLowerCase();
    if (u == p.username) return;
    final why = usernameProblem(u);
    if (why != null) throw AccountError(why);
    final old = p.username;
    p.username = u;
    await store.saveProfile(p, oldUsername: old);
    profile = p;
    _notify();
  }

  /// Shows [id] (one of [emblemIds]) instead of the photo; empty for the photo.
  Future<void> setEmblem(String id) async {
    if (id.isNotEmpty && !emblemIds.contains(id)) throw const AccountError('Unknown emblem.');
    final p = _mine.copy()..emblem = id;
    await store.saveProfile(p, oldUsername: p.username);
    profile = p;
    _notify();
  }

  // ---- Friends ----------------------------------------------------------------------------------

  /// Players whose username starts with what was typed (an @ in front is fine), not you.
  Future<List<Profile>> search(String typed) async {
    _me;
    final q = typed.trim().toLowerCase().replaceFirst(RegExp('^@'), '');
    if (q.length < 2) return const [];
    final found = await store.searchUsernames(q);
    return [
      for (final p in found)
        if (p.uid != user!.uid) p,
    ];
  }

  bool isFriend(String uid) => friends.any((f) => f.uid == uid);
  bool requested(String uid) => outgoing.any((r) => r.to == uid);
  FriendRequest? requestFrom(String uid) => incoming.where((r) => r.from == uid).firstOrNull;

  /// Sends a friend request, or, if they already asked you, makes you friends. Returns what
  /// to tell the person.
  Future<String> addFriend(Profile other) async {
    final me = _me;
    final mine = _mine;
    if (other.uid == me) throw const AccountError('That is you.');
    if (await store.areFriends(me, other.uid)) return 'You are already friends with ${other.name}.';
    final theirs = await store.request(other.uid, me);
    if (theirs != null) {
      await store.acceptRequest(theirs, now());
      return 'You and ${other.name} are now friends.';
    }
    if (await store.request(me, other.uid) != null) return 'Request already sent to ${other.name}.';
    await store.sendRequest(
      FriendRequest(
        from: me,
        to: other.uid,
        fromName: mine.name,
        fromUsername: mine.username,
        fromPhoto: mine.photo,
        toName: other.name,
        toUsername: other.username,
        createdAt: now(),
      ),
    );
    return 'Friend request sent to ${other.name}.';
  }

  /// [addFriend] for someone known only by uid, such as a player from a past match.
  Future<String> addFriendByUid(String uid) async {
    final p = await store.profile(uid);
    if (p == null) throw const AccountError('That player has no account any more.');
    return addFriend(p);
  }

  /// [addFriend] for an exact username, as in an add-me link.
  Future<String> addFriendByUsername(String username) async {
    final u = username.trim().toLowerCase().replaceFirst(RegExp('^@'), '');
    final hit = (await store.searchUsernames(u)).where((p) => p.username == u).firstOrNull;
    if (hit == null) throw AccountError('Nobody is called @$u.');
    return addFriend(hit);
  }

  Future<void> accept(FriendRequest r) async {
    if (r.to != _me) throw const AccountError('That request is not for you.');
    await store.acceptRequest(r, now());
  }

  /// Declines a request to you, or withdraws one you sent.
  Future<void> dismiss(FriendRequest r) => store.deleteRequest(r.from, r.to);

  Future<void> removeFriend(String uid) => store.removeFriend(_me, uid);

  // ---- Invites ----------------------------------------------------------------------------------

  /// Invites a friend to the private room [room].
  Future<void> invite(String friendUid, String room) async {
    final me = _me;
    if (!isFriend(friendUid) && !await store.areFriends(me, friendUid)) {
      throw const AccountError('You can only invite friends.');
    }
    await store.sendInvite(GameInvite(from: me, to: friendUid, fromName: _mine.name, room: room, createdAt: now()));
  }

  Future<void> dismissInvite(GameInvite i) => store.deleteInvite(i.from, i.to);

  // ---- Stats ------------------------------------------------------------------------------------

  /// Counts a finished online match on the profile (once per room), with who was there.
  Future<void> recordMatch(
    String room, {
    required bool won,
    List<String> players = const [],
    List<String> others = const [],
  }) async {
    final u = user;
    if (u == null || u.guest || profile == null) return;
    try {
      await store.recordMatch(
        u.uid,
        MatchRecord(
          room: room,
          won: won,
          at: now(),
          players: players,
          others: [
            for (final o in others)
              if (o != u.uid) o,
          ],
        ),
      );
    } on Object catch (e) {
      debugPrint('Match not counted: $e');
    }
  }
}
