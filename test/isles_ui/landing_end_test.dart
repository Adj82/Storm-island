import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:stormbound_client/core/prefs.dart';
import 'package:stormbound_client/isles/isles.dart';
import 'package:stormbound_client/isles_ui/start_screen.dart';
import 'package:stormbound_client/isles_ui/table.dart';

void main() {
  for (final size in const [Size(1440, 1000), Size(390, 844)]) {
    testWidgets('a saved match can be ended from the landing page at ${size.width}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Prefs.islesMatch.value = SavedTable(GameConfig(seed: 3, names: const ['A', 'B', 'C']), const [
        Seat.human,
        Seat.human,
        Seat.bot,
      ], const []).encode();

      await tester.pumpWidget(const MaterialApp(home: IslesHomeScreen()));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('continueMatch')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('endSaved')));
      await tester.tap(find.byKey(const Key('endSaved')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, 'End match'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(Prefs.islesMatch.value, isEmpty);
      expect(find.byKey(const Key('continueMatch')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the home sound button turns all sound, music too, off and on', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Prefs.sound.value = true;
    Prefs.music.value = true;
    await tester.pumpWidget(const MaterialApp(home: IslesHomeScreen()));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

    await tester.tap(find.byKey(const Key('homeSound')));
    await tester.pump();
    expect((Prefs.sound.value, Prefs.music.value), (false, false));
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    await tester.tap(find.byKey(const Key('homeSound')));
    await tester.pump();
    expect((Prefs.sound.value, Prefs.music.value), (true, true));
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
