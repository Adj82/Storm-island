import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/table.dart';
import 'package:stormbound_client/isles_ui/tutorial.dart';

void main() {
  testWidgets('the tutorial match plays to the end, stopping for its lessons', (tester) async {
    final tutor = Tutor();
    final t = TableCubit(
      config: GameConfig(seed: TutorialScreen.seed, names: const ['Me', 'Gale', 'Ember']),
      seats: const [Seat.human, Seat.bot, Seat.bot],
      levels: const [BotLevel.easy, BotLevel.easy, BotLevel.easy],
      botDelay: Duration.zero,
      tutor: tutor,
    );
    final order = <String>[];
    final me = Bot(0);
    for (var i = 0; i < 20000 && !(t.game.isOver && tutor.seen.contains(Lessons.endId)); i++) {
      if (tutor.showing != null) {
        order.add(tutor.showing!.id);
        // the bots wait while a lesson is open
        final moves = t.game.history.length;
        await tester.pump(const Duration(seconds: 5));
        expect(t.game.history.length, moves, reason: 'nothing moves under ${tutor.showing!.id}');
        t.lessonDone();
      } else if (t.myMove && !tutor.holding) {
        final a = me.decide(t.game);
        expect(t.act(t.game.validate(a) == null ? a : me.finish(t.game)), isNull);
      } else {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }
    expect(t.game.isOver, isTrue);
    expect(order.take(5), ['welcome', 'tiles', 'numbers', 'pieces', 'setup']);
    for (final id in ['home', 'passage', 'second', 'table', 'roll', 'moves', 'warning', 'patterns', 'final', 'end']) {
      expect(order, contains(id));
    }
    expect(order.toSet().length, order.length, reason: 'each lesson once');
    await t.close();
  });

  test('skipping the guide stops every lesson', () {
    final tutor = Tutor();
    final g = Game(GameConfig(seed: 1, names: const ['a', 'b', 'c']));
    tutor.skipAll();
    tutor.update(g, 0, () {});
    expect(tutor.holding, isFalse);
  });
}
