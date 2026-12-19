/// Accounts in Firebase: Google sign-in through Firebase Auth, and in Firestore
/// `profiles/{uid}`, `usernames/{name}`, `users/{uid}/friends/{uid}`,
/// `users/{uid}/matches/{room}`, `friendRequests/{from}_{to}` and `invites/{from}_{to}`.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../online/firestore_store.dart';
import 'account.dart';
import 'account_store.dart';
import 'accounts.dart';

/// Starts accounts once Firebase is up. Returns why accounts are unavailable, or null.
Future<String?> bootAccounts() async {
  final why = await startFirebase();
  if (why != null) return why;
  Accounts.current.value ??= Accounts(FirestoreAccountStore())..start();
  return null;
}

class FirestoreAccountStore implements AccountStore {
  FirestoreAccountStore({FirebaseFirestore? db, FirebaseAuth? auth})
    : _db = db ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> get _profiles => _db.collection('profiles');
  CollectionReference<Map<String, dynamic>> get _requests => _db.collection('friendRequests');
  CollectionReference<Map<String, dynamic>> get _invites => _db.collection('invites');
  DocumentReference<Map<String, dynamic>> _username(String name) => _db.collection('usernames').doc(name);
  CollectionReference<Map<String, dynamic>> _friends(String uid) =>
      _db.collection('users').doc(uid).collection('friends');
  CollectionReference<Map<String, dynamic>> _matches(String uid) =>
      _db.collection('users').doc(uid).collection('matches');

  static AuthUser? _toUser(User? u) {
    if (u == null) return null;
    final google = u.providerData.where((p) => p.providerId == 'google.com').firstOrNull;
    return AuthUser(
      uid: u.uid,
      guest: u.isAnonymous,
      name: u.displayName ?? google?.displayName,
      photo: u.photoURL ?? google?.photoURL,
      email: u.email ?? google?.email,
    );
  }

  @override
  AuthUser? get currentUser => _toUser(_auth.currentUser);

  @override
  Stream<AuthUser?> userChanges() => _auth.userChanges().map(_toUser);

  GoogleAuthProvider get _google => GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});

  /// On Android and iOS Google's own sign-in sheet gives an ID token for Firebase; the
  /// web uses Firebase's pop-up instead.
  static Future<void>? _nativeReady;

  Future<AuthCredential> _nativeCredential() async {
    _nativeReady ??= GoogleSignIn.instance.initialize();
    await _nativeReady;
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw const AccountError('Google did not return a sign-in token.');
      return GoogleAuthProvider.credential(idToken: token);
    } on GoogleSignInException catch (e) {
      debugPrint('Google sign-in failed: ${e.code} ${e.description}');
      throw AccountError(
        e.code == GoogleSignInExceptionCode.canceled
            ? 'Sign-in was cancelled.'
            : 'Could not sign in with Google (${e.code.name}).',
      );
    }
  }

  @override
  Future<AuthUser> signInWithGoogle() async {
    final current = _auth.currentUser;
    final native = kIsWeb ? null : await _nativeCredential();
    UserCredential cred;
    try {
      if (current != null && current.isAnonymous) {
        // Keep the guest's uid, so a seat they hold in a room stays theirs.
        cred = native != null ? await current.linkWithCredential(native) : await current.linkWithPopup(_google);
      } else {
        cred = native != null ? await _auth.signInWithCredential(native) : await _auth.signInWithPopup(_google);
      }
    } on FirebaseAuthException catch (e) {
      final existing = e.credential ?? native;
      if ((e.code == 'credential-already-in-use' || e.code == 'email-already-in-use') && existing != null) {
        // This Google account already has a Storm Island account: switch to it.
        try {
          cred = await _auth.signInWithCredential(existing);
        } on FirebaseAuthException catch (e) {
          throw AccountError(_authMessage(e));
        }
      } else {
        throw AccountError(_authMessage(e));
      }
    }
    final u = _toUser(cred.user);
    if (u == null) throw const AccountError('Could not sign in.');
    return u;
  }

  static String _authMessage(FirebaseAuthException e) {
    debugPrint('Google sign-in failed: ${e.code} ${e.message}');
    return switch (e.code) {
      'popup-closed-by-user' ||
      'cancelled-popup-request' ||
      'web-context-canceled' ||
      'web-context-cancelled' => 'Sign-in was cancelled.',
      'popup-blocked' => 'Your browser blocked the sign-in window. Allow pop-ups for this site and try again.',
      'operation-not-allowed' => 'Google sign-in is not switched on for this game yet.',
      'unauthorized-domain' => 'This website is not allowed to sign in yet.',
      'network-request-failed' => 'No connection. Check your internet and try again.',
      _ => 'Could not sign in (${e.code}).',
    };
  }

  @override
  Future<void> signOut() async {
    // so the next sign-in on a phone offers the choice of account again
    if (!kIsWeb && _nativeReady != null) await GoogleSignIn.instance.signOut().catchError((Object _) {});
    await _auth.signOut();
  }

  // ---- Profiles ---------------------------------------------------------------------------------

  @override
  Future<Profile?> profile(String uid) async {
    final s = await _profiles.doc(uid).get();
    return s.exists ? Profile.fromMap(uid, s.data()!) : null;
  }

  @override
  Stream<Profile?> watchProfile(String uid) =>
      _profiles.doc(uid).snapshots().map((s) => s.exists ? Profile.fromMap(uid, s.data()!) : null);

  @override
  Stream<List<Profile>> watchProfiles(List<String> uids) {
    // Firestore takes at most 30 ids per "in" query, so larger lists are read in parts.
    final parts = [
      for (var i = 0; i < uids.length; i += 30) uids.sublist(i, i + 30 > uids.length ? uids.length : i + 30),
    ];
    late final StreamController<List<Profile>> out;
    final latest = List<List<Profile>?>.filled(parts.length, null);
    final subs = <StreamSubscription<Object?>>[];
    out = StreamController<List<Profile>>(
      onListen: () {
        for (var i = 0; i < parts.length; i++) {
          subs.add(
            _profiles.where(FieldPath.documentId, whereIn: parts[i]).limit(30).snapshots().listen((q) {
              latest[i] = [for (final d in q.docs) Profile.fromMap(d.id, d.data())];
              if (latest.every((l) => l != null)) out.add([for (final l in latest) ...l!]);
            }, onError: out.addError),
          );
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Future<List<Profile>> searchUsernames(String prefix) async {
    final q = await _profiles
        .where('username', isGreaterThanOrEqualTo: prefix)
        .where('username', isLessThan: '$prefix')
        .orderBy('username')
        .limit(20)
        .get();
    return [for (final d in q.docs) Profile.fromMap(d.id, d.data())];
  }

  @override
  Future<void> saveProfile(Profile p, {String? oldUsername}) async {
    try {
      await _db.runTransaction((tx) async {
        final claim = _username(p.username);
        final snap = await tx.get(claim);
        if (snap.exists && snap.data()?['uid'] != p.uid) throw const AccountError('That username is taken.');
        if (!snap.exists) tx.set(claim, {'uid': p.uid});
        if (oldUsername != null && oldUsername != p.username) tx.delete(_username(oldUsername));
        if (oldUsername == null) {
          tx.set(_profiles.doc(p.uid), p.toMap());
        } else {
          // Only what the player edits, so match counts kept on the server are not overwritten.
          tx.update(_profiles.doc(p.uid), {
            'name': p.name,
            'username': p.username,
            'photo': p.photo,
            'emblem': p.emblem,
          });
        }
      });
    } on AccountError {
      rethrow;
    } on FirebaseException catch (e) {
      throw AccountError(_dataMessage(e));
    }
  }

  static String _dataMessage(FirebaseException e) {
    debugPrint('Account change failed: ${e.code} ${e.message}');
    return switch (e.code) {
      'permission-denied' => 'The server refused that change.',
      'unavailable' => 'No connection to the game server.',
      _ => 'Something went wrong (${e.code}).',
    };
  }

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on FirebaseException catch (e) {
      throw AccountError(_dataMessage(e));
    }
  }

  @override
  Future<void> touch(String uid, int now) => _profiles.doc(uid).update({'lastSeen': now});

  @override
  Future<void> recordConsent(String uid, String version, int at) =>
      _guard(() => _profiles.doc(uid).update({'termsVersion': version, 'termsAt': at}));

  @override
  Future<bool> recordMatch(String uid, MatchRecord match) => _db.runTransaction((tx) async {
    final ref = _matches(uid).doc(match.room);
    if ((await tx.get(ref)).exists) return false;
    tx.set(ref, match.toMap());
    // lastMatch names the record written alongside, which the database rules check.
    tx.update(_profiles.doc(uid), {
      'played': FieldValue.increment(1),
      'won': FieldValue.increment(match.won ? 1 : 0),
      'lastMatch': match.room,
    });
    return true;
  });

  @override
  Stream<List<MatchRecord>> watchHistory(String uid) => _matches(uid)
      .orderBy('at', descending: true)
      .limit(20)
      .snapshots()
      .map((q) => [for (final d in q.docs) MatchRecord.fromMap(d.id, d.data())]);

  // ---- Friends ----------------------------------------------------------------------------------

  @override
  Stream<List<String>> watchFriendIds(String uid) =>
      _friends(uid).snapshots().map((q) => [for (final d in q.docs) d.id]..sort());

  @override
  Future<bool> areFriends(String a, String b) async => (await _friends(a).doc(b).get()).exists;

  @override
  Stream<List<FriendRequest>> watchRequestsTo(String uid) => _requests
      .where('to', isEqualTo: uid)
      .snapshots()
      .map((q) => [for (final d in q.docs) FriendRequest.fromMap(d.data())]..sort((a, b) => b.createdAt - a.createdAt));

  @override
  Stream<List<FriendRequest>> watchRequestsFrom(String uid) => _requests
      .where('from', isEqualTo: uid)
      .snapshots()
      .map((q) => [for (final d in q.docs) FriendRequest.fromMap(d.data())]..sort((a, b) => b.createdAt - a.createdAt));

  @override
  Future<FriendRequest?> request(String from, String to) async {
    final s = await _requests.doc(requestId(from, to)).get();
    return s.exists ? FriendRequest.fromMap(s.data()!) : null;
  }

  @override
  Future<void> sendRequest(FriendRequest r) => _guard(() => _requests.doc(r.id).set(r.toMap()));

  @override
  Future<void> acceptRequest(FriendRequest r, int now) => _guard(() async {
    final b = _db.batch()
      ..set(_friends(r.to).doc(r.from), {'since': now})
      ..set(_friends(r.from).doc(r.to), {'since': now})
      ..delete(_requests.doc(r.id));
    await b.commit();
  });

  @override
  Future<void> deleteRequest(String from, String to) => _guard(() => _requests.doc(requestId(from, to)).delete());

  @override
  Future<void> removeFriend(String me, String other) => _guard(() async {
    final b = _db.batch()
      ..delete(_friends(me).doc(other))
      ..delete(_friends(other).doc(me));
    await b.commit();
  });

  // ---- Invites ----------------------------------------------------------------------------------

  @override
  Future<void> sendInvite(GameInvite i) => _guard(() => _invites.doc(i.id).set(i.toMap()));

  @override
  Stream<List<GameInvite>> watchInvitesTo(String uid) => _invites
      .where('to', isEqualTo: uid)
      .snapshots()
      .map((q) => [for (final d in q.docs) GameInvite.fromMap(d.data())]..sort((a, b) => b.createdAt - a.createdAt));

  @override
  Future<void> deleteInvite(String from, String to) => _guard(() => _invites.doc(requestId(from, to)).delete());

  // ---- Deleting ---------------------------------------------------------------------------------

  @override
  Future<void> deleteAccount(String uid) => _guard(() async {
    // The profile goes first: the rules only let match records go once it has.
    final refs = <DocumentReference<Map<String, dynamic>>>[_profiles.doc(uid)];
    for (final f in (await _friends(uid).get()).docs) {
      refs
        ..add(f.reference)
        ..add(_friends(f.id).doc(uid));
    }
    for (final field in ['from', 'to']) {
      refs
        ..addAll((await _requests.where(field, isEqualTo: uid).get()).docs.map((d) => d.reference))
        ..addAll((await _invites.where(field, isEqualTo: uid).get()).docs.map((d) => d.reference));
    }
    refs.addAll((await _matches(uid).get()).docs.map((d) => d.reference));
    final p = await profile(uid);
    if (p != null && p.username.isNotEmpty) refs.add(_username(p.username));
    for (var i = 0; i < refs.length; i += 400) {
      final b = _db.batch();
      for (final r in refs.skip(i).take(400)) {
        b.delete(r);
      }
      await b.commit();
    }
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code != 'requires-recent-login') throw AccountError(_authMessage(e));
      // Firebase wants a fresh sign-in before an account is removed.
      try {
        if (kIsWeb) {
          await user.reauthenticateWithPopup(_google);
        } else {
          await user.reauthenticateWithCredential(await _nativeCredential());
        }
        await user.delete();
      } on FirebaseAuthException catch (e) {
        throw AccountError(_authMessage(e));
      }
    }
    await signOut();
  });
}
