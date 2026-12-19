/// Rooms in Cloud Firestore, one document each at `rooms/{code}`; players sign in anonymously.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'room.dart';
import 'store.dart';

/// Starts Firebase once. Returns why online play is unavailable, or null when it is ready.
Future<String?> startFirebase() => _started ??= _start();
Future<String?>? _started;

Future<String?> _start() async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    return null;
  } on Object catch (e) {
    debugPrint('Firebase did not start: $e');
    _started = null; // let a later attempt try again
    return e is UnsupportedError
        ? 'Online play is not set up in this build yet (see docs/ONLINE.md).'
        : 'Could not reach the game server. Check your connection.';
  }
}

/// When Firestore deletes a room by itself (a TTL policy on `rooms.expireAt`, set up in the
/// Firebase console): 400 days after it was made. India's DPDP Rules ask for logs to be kept a
/// year; after that a finished match is no longer needed. Kept in step with firestore.rules.
const roomKeptFor = Duration(days: 400);

Timestamp expireAt(Room r) => Timestamp.fromMillisecondsSinceEpoch(r.createdAt + roomKeptFor.inMilliseconds);

class FirestoreRoomStore implements RoomStore {
  FirestoreRoomStore({FirebaseFirestore? db, FirebaseAuth? auth})
    : _db = db ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> get _rooms => _db.collection('rooms');

  @override
  Future<String> signIn() async {
    // Online play needs a Google account (the app signs in before anything else); guest
    // accounts are refused by the database rules.
    final user = _auth.currentUser;
    if (user == null || user.isAnonymous) throw const RoomError('Sign in with Google to play online.');
    return user.uid;
  }

  @override
  Stream<Room?> watch(String code) =>
      _rooms.doc(code).snapshots().map((s) => s.exists ? Room.fromMap(s.data()!) : null);

  @override
  Future<T> transact<T>(String code, T Function(Room? room, void Function(Room room) write) body) async {
    try {
      return await _db.runTransaction((tx) async {
        final ref = _rooms.doc(code);
        final snap = await tx.get(ref);
        final room = snap.exists ? Room.fromMap(snap.data()!) : null;
        return body(room, (r) => tx.set(ref, {...r.toMap(), 'expireAt': expireAt(r)}));
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') throw const RoomError('The server refused that change.');
      if (e.code == 'unavailable') throw const RoomError('No connection to the game server.');
      rethrow;
    }
  }

  @override
  Future<List<Room>> openQuickRooms() async {
    final q = await _rooms.where('private', isEqualTo: false).where('status', isEqualTo: 'lobby').limit(20).get();
    return [for (final d in q.docs) Room.fromMap(d.data())]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }
}
