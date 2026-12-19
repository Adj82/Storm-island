/// Sound effects for the game.
library;

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../core/prefs.dart';

/// The game's sounds (assets/sounds): one-off cues and a quiet ambient loop, off when the
/// player turns sound off.
abstract final class SoundFx {
  static bool _enabled = false;
  static final Map<String, AudioPlayer> _players = {};

  static void enable() => _enabled = true;

  /// Sounds that may overlap themselves (a bolt for each building the Reckoning strikes, lava
  /// landing on tile after tile), and how many at once; any other restarts if played again.
  static const _voices = {'isles_strike': 3, 'isles_strike2': 3, 'isles_shield': 2, 'isles_lava': 2, 'isles_ruin': 2};
  static final Map<String, int> _next = {};

  static AudioPlayer _player(String name, int voice) =>
      _players.putIfAbsent('$name#$voice', () => AudioPlayer()..setReleaseMode(ReleaseMode.stop));

  static Future<void> play(String name, {double volume = 0.8}) async {
    if (!_enabled || !Prefs.sound.value) return;
    try {
      final voices = _voices[name] ?? 1;
      final voice = _next[name] = ((_next[name] ?? -1) + 1) % voices;
      final player = _player(name, voice);
      await player.stop();
      // a calm table is a little quieter
      await player.play(AssetSource('sounds/$name.wav'), volume: volume * (Prefs.calm.value ? 0.8 : 1.0));
    } on Object catch (e) {
      debugPrint('Sound $name failed: $e');
    }
  }

  /// Loads [names] ahead of time (a disaster's sounds, once it is announced), so they start on
  /// time when it strikes.
  static void prepare(Iterable<String> names) {
    if (!_enabled || !Prefs.sound.value) return;
    for (final name in names) {
      for (var v = 0; v < (_voices[name] ?? 1); v++) {
        final player = _player(name, v);
        if (player.source == null) {
          unawaited(player.setSource(AssetSource('sounds/$name.wav')).catchError((Object _) {}));
        }
      }
    }
  }

  /// Plays [name] after [seconds].
  static void later(String name, double seconds, {double volume = 0.8}) {
    if (!_enabled) return;
    if (seconds <= 0) {
      unawaited(play(name, volume: volume));
    } else {
      Timer(Duration(milliseconds: (seconds * 1000).round()), () => unawaited(play(name, volume: volume)));
    }
  }

  static AudioPlayer? _loop;
  static String? _loopName;
  static double _loopVolume = 0.4;

  /// Keeps [name] looping quietly underneath everything (while sound is on) until [stopLoop].
  static void loop(String name, {double volume = 0.4}) {
    if (!_enabled) return;
    _loopName = name;
    _loopVolume = volume;
    Prefs.sound.removeListener(_soundChanged);
    Prefs.sound.addListener(_soundChanged);
    _soundChanged();
  }

  static void stopLoop() {
    _loopName = null;
    Prefs.sound.removeListener(_soundChanged);
    _soundChanged();
  }

  static void _soundChanged() {
    unawaited(() async {
      try {
        final name = _loopName;
        if (name == null || !Prefs.sound.value) {
          await _loop?.stop();
          return;
        }
        final player = _loop ??= AudioPlayer();
        await player.setReleaseMode(ReleaseMode.loop);
        await player.play(AssetSource('sounds/$name.wav'), volume: _loopVolume);
      } on Object catch (e) {
        debugPrint('Sound loop failed: $e');
      }
    }());
  }

  // ---- Music --------------------------------------------------------------------------------

  static AudioPlayer? _music;
  static bool _musicWanted = false;

  /// Starts the match music (assets/sounds/isles_music.mp3, a seamless loop) while music is on.
  static void startMusic() {
    if (!_enabled) return;
    _musicWanted = true;
    Prefs.music.removeListener(_musicChanged);
    Prefs.music.addListener(_musicChanged);
    _musicChanged();
  }

  static void stopMusic() {
    _musicWanted = false;
    Prefs.music.removeListener(_musicChanged);
    _musicChanged();
  }

  static void _musicChanged() {
    unawaited(() async {
      try {
        if (!_musicWanted || !Prefs.music.value) {
          await _music?.pause();
          return;
        }
        final player = _music ??= AudioPlayer();
        if (player.state == PlayerState.paused) {
          await player.resume();
          return;
        }
        await player.setReleaseMode(ReleaseMode.loop);
        await player.play(AssetSource('sounds/isles_music.mp3'), volume: 0.32);
      } on Object catch (e) {
        debugPrint('Music failed: $e');
      }
    }());
  }
}
