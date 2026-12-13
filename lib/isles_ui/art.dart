/// The board's rendered art: sprites made in Blender (tools/art) and the manifest that says
/// where each one anchors. Loaded once; until it is ready (and in tests, which never load
/// it) the board draws its plain flat version instead.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../isles/isles.dart';

/// One rendered picture and the pixel in it that sits on its board point.
class Sprite {
  const Sprite(this.image, this.ax, this.ay, this.ppu);
  final ui.Image image;

  /// The anchor: where the board point (a tile's centre, a corner, a side's middle) lands.
  final double ax, ay;

  /// Pixels per world unit (a tile's corner radius) it was rendered at.
  final double ppu;
}

class IslesArt extends ChangeNotifier {
  IslesArt._();
  static final instance = IslesArt._();

  /// The camera's angle above the horizon: the board's depth is squashed by sin of it and
  /// heights rise by cos of it.
  static const elevation = 38 * math.pi / 180;
  static final double squash = math.sin(elevation);
  static final double rise = math.cos(elevation);

  /// Sprite names for players 0 to 3.
  static const colours = ['red', 'blue', 'gold', 'ivory'];

  final Map<String, Sprite> sprites = {};

  /// Where each harbour's badge goes, relative to the board's centre, in world units.
  final Map<Edge, Offset> badges = {};

  bool get ready => _ready;
  bool _ready = false;
  Future<void>? _loading;

  /// Starts loading (once). Failing leaves the flat board in place.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final manifest = jsonDecode(await rootBundle.loadString('assets/isles/sprites.json')) as Map<String, dynamic>;
      final jobs = <Future<void>>[];
      for (final MapEntry(key: name, value: entry) in manifest.entries) {
        if (entry is Map<String, dynamic> && entry['file'] is String) {
          jobs.add(_sprite(name, entry));
        }
      }
      for (final b in (manifest['harbour_badges'] as List<dynamic>? ?? const [])) {
        final m = b as Map<String, dynamic>;
        final side = m['side'] as List<dynamic>;
        final edge = Edge(Hex.fromJson(side[0] as List<dynamic>), Hex.fromJson(side[1] as List<dynamic>));
        badges[edge] = Offset((m['x'] as num).toDouble(), (m['y'] as num).toDouble());
      }
      await Future.wait(jobs);
      _ready = sprites.isNotEmpty;
      notifyListeners();
    } catch (e) {
      debugPrint('Board art not loaded, using the flat board: $e');
    }
  }

  Future<void> _sprite(String name, Map<String, dynamic> e) async {
    final data = await rootBundle.load(e['file'] as String);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    sprites[name] = Sprite(
      frame.image,
      (e['ax'] as num).toDouble(),
      (e['ay'] as num).toDouble(),
      (e['ppu'] as num).toDouble(),
    );
  }

  /// The disaster still showing on [t]'s land: flooded or under ash for 2 rounds after it
  /// strikes, and for as long as it stops the tile making anything. Null when the land looks normal.
  static EventKind? scar(Game g, Tile t) {
    final e = t.activeEffect(g.round);
    if (e == null || e.cause == EventKind.apocalypse) return null;
    return g.round - e.start < 2 || t.multiplier(g.round) == 0 ? e.cause : null;
  }

  static String terrainKey(Terrain t) => switch (t) {
    Terrain.fields => 'fields',
    Terrain.forest => 'forest',
    Terrain.quarry => 'quarry',
    Terrain.fishery => 'fishery',
    Terrain.clayPit => 'clay',
    Terrain.desert => 'desert',
  };
}
