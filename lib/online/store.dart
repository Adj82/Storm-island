/// Where rooms are kept. The app uses Firestore ([FirestoreRoomStore] in firestore_store.dart);
/// tests use [MemoryRoomStore], which behaves the same way without a network.
library;

import 'dart:async';

import 'room.dart';

/// A refusal the person should see, such as "No room has that code."
class RoomError implements Exception {
  const RoomError(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class RoomStore {
  /// Returns this device's user id (the signed-in account).
  Future<String> signIn();

  /// The room as it changes; null while it does not exist.
  Stream<Room?> watch(String code);

  /// Reads the room, lets [body] change it, and writes the change, all at once: if someone
  /// else changed the room in between, [body] runs again on the newer room. [body] calls
  /// `write` with the room to save (or does not, to change nothing) and may throw [RoomError].
  Future<T> transact<T>(String code, T Function(Room? room, void Function(Room room) write) body);

  /// Quick Match rooms still waiting for players, oldest first.
  Future<List<Room>> openQuickRooms();
}

/// Rooms in memory, for tests and for trying the screens without Firebase.
class MemoryRoomStore implements RoomStore {
  MemoryRoomStore({this.uid = 'me'});

  /// The uid [signIn] returns; tests make one store view per simulated device with [as].
  final String uid;
  final _rooms = <String, Map<String, Object?>>{};
  final _changes = StreamController<String>.broadcast(sync: true);
  int writes = 0;

  /// Another device using the same rooms.
  MemoryRoomStore as(String otherUid) => _View(this, otherUid);

  @override
  Future<String> signIn() async => uid;

  @override
  Stream<Room?> watch(String code) async* {
    Room? read() => _rooms[code] == null ? null : Room.fromMap(_rooms[code]!.cast<String, dynamic>());
    final updates = _changes.stream.where((c) => c == code);
    yield read();
    await for (final _ in updates) {
      yield read();
    }
  }

  @override
  Future<T> transact<T>(String code, T Function(Room? room, void Function(Room room) write) body) async {
    await Future<void>.delayed(Duration.zero);
    final current = _rooms[code] == null ? null : Room.fromMap(_rooms[code]!.cast<String, dynamic>());
    Room? written;
    final result = body(current, (r) => written = r);
    if (written != null) {
      _rooms[code] = written!.toMap();
      writes++;
      _changes.add(code);
    }
    return result;
  }

  @override
  Future<List<Room>> openQuickRooms() async => [
    for (final m in _rooms.values)
      if (m['private'] == false && m['status'] == RoomStatus.lobby.name) Room.fromMap(m.cast<String, dynamic>()),
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

class _View extends MemoryRoomStore {
  _View(this._base, String uid) : super(uid: uid);
  final MemoryRoomStore _base;

  @override
  MemoryRoomStore as(String otherUid) => _base.as(otherUid);
  @override
  Stream<Room?> watch(String code) => _base.watch(code);
  @override
  Future<T> transact<T>(String code, T Function(Room? room, void Function(Room room) write) body) =>
      _base.transact(code, body);
  @override
  Future<List<Room>> openQuickRooms() => _base.openQuickRooms();
  @override
  int get writes => _base.writes;
}
