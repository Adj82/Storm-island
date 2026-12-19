import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/board_fx.dart';

/// The cue each bot move makes, over whole games: every cue is a real sound, and the
/// moves that matter make theirs.
void main() {
  test('board changes play the matching sounds', () {
    final heard = <String>{};
    var reckonings = 0;
    for (final seed in [1, 2, 3]) {
      final g = Game(GameConfig(seed: seed, names: ['Ana', 'Bo', 'Cy', 'Di']));
      for (var i = 0; i < 3000 && !g.isOver; i++) {
        final before = BoardSnapshot.of(g);
        final a = Bot(g.actor).decide(g);
        g.apply(a);
        final cues = before.soundsTo(g).map((c) => c.$1).toList();
        if (a is Roll) expect(cues, contains('isles_dice'));
        // a disaster sounds as it plays out: the Reckoning a bolt for each building it strikes
        if (!identical(g.lastEvent, before.last) && g.lastEvent != null) {
          switch (g.lastEvent!.kind) {
            case EventKind.flood:
              expect(cues, contains('isles_flood'));
            case EventKind.volcano:
              expect(cues, contains('isles_volcano'));
            case EventKind.reckoning:
              final bolts = cues.where((c) => c == 'isles_strike' || c == 'isles_strike2' || c == 'isles_shield');
              expect(bolts.length, before.buildings.isEmpty ? 2 : before.buildings.length);
              reckonings++;
          }
        }
        if (a is BuildInn || a is BuildGuildhall || a is BuildPassage) expect(cues, contains('isles_build'));
        heard.addAll(cues);
      }
    }
    for (final name in heard) {
      expect(File('assets/sounds/$name.wav').existsSync(), isTrue, reason: name);
    }
    expect(reckonings, greaterThan(0));
    expect(heard, containsAll(['isles_flood', 'isles_volcano', 'isles_lava', 'isles_storm', 'isles_strike']));
    expect(heard, containsAll(['isles_dice', 'isles_build', 'isles_harvest', 'isles_seven', 'isles_turn']));
  });
}
