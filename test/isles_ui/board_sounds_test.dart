import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/board_fx.dart';

/// The cue each bot move makes, over whole games: every cue is a real sound, and the
/// moves that matter make theirs.
void main() {
  test('board changes play the matching sounds', () {
    final heard = <String>{};
    for (final seed in [1, 2, 3]) {
      final g = Game(GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']));
      for (var i = 0; i < 3000 && !g.isOver; i++) {
        final before = BoardSnapshot.of(g);
        final a = Bot(g.actor).decide(g);
        g.apply(a);
        final cues = before.soundsTo(g).map((c) => c.$1).toList();
        if (a is Roll) expect(cues, contains('isles_dice'));
        if (a is BuildInn || a is BuildGuildhall || a is BuildPassage) expect(cues, contains('isles_build'));
        heard.addAll(cues);
      }
    }
    for (final name in heard) {
      expect(File('assets/sounds/$name.wav').existsSync(), isTrue, reason: name);
    }
    expect(heard, containsAll(['isles_dice', 'isles_build', 'isles_harvest', 'isles_seven', 'isles_turn']));
  });
}
