import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings and saved state kept on the device between visits.
abstract final class Prefs {
  static final sound = ValueNotifier<bool>(true);
  static final name = ValueNotifier<String>('');

  /// Background music during matches (sound effects follow [sound]).
  static final music = ValueNotifier<bool>(true);

  /// The bot level last picked for solo play: easy, normal or hard.
  static final botLevel = ValueNotifier<String>('normal');

  /// How many players the last solo match had (3 or 4).
  static final soloPlayers = ValueNotifier<int>(4);

  /// The tutorial has been finished or skipped once.
  static final tutorialDone = ValueNotifier<bool>(false);

  /// The unfinished pass & play match, as JSON (empty when there is none).
  static final islesMatch = ValueNotifier<String>('');

  /// The code of the online room this device last sat in, to rejoin after a refresh.
  static final islesRoom = ValueNotifier<String>('');

  /// The "3D board" setting: matches show the 3D board (web only for now). On by default; off
  /// shows the 2D board. Saved under a new name since the 3D board stopped being a beta, so a
  /// choice made in the beta doesn't keep players on the 2D board.
  static final board3d = ValueNotifier<bool>(true);

  /// How quickly bots move in a match: 'relaxed', 'normal' or 'quick' (in-match settings).
  static final botSpeed = ValueNotifier<String>('normal');

  /// Show the hint line over the island that says what to do next.
  static final hints = ValueNotifier<bool>(true);

  /// Fewer moving effects in matches: no flying cards or big announcements.
  static final calm = ValueNotifier<bool>(false);

  /// A lighter 3D board for laptops that run hot or on battery: the board's lowest quality,
  /// drawn 20 times a second.
  static final batterySaver = ValueNotifier<bool>(false);

  /// When the numbers on the island show: 'auto' (while pointing at the island, and on a roll,
  /// as both boards do by default), 'always' or 'off' (a rolled number still pops up).
  static final numbers = ValueNotifier<String>('auto');

  /// The version of the Terms and Privacy Policy (lib/core/legal.dart) this device agreed to
  /// before signing in; empty before that.
  static final termsAccepted = ValueNotifier<String>('');

  static SharedPreferences? _store;

  static Future<void> load() async {
    if (_store != null) return;
    try {
      final store = await SharedPreferences.getInstance();
      _store = store;
      name.value = store.getString('name') ?? name.value;
      sound.value = store.getBool('sound') ?? sound.value;
      music.value = store.getBool('music') ?? music.value;
      botLevel.value = store.getString('botLevel') ?? botLevel.value;
      soloPlayers.value = store.getInt('soloPlayers') ?? soloPlayers.value;
      tutorialDone.value = store.getBool('tutorialDone') ?? tutorialDone.value;
      islesMatch.value = store.getString('islesMatch') ?? islesMatch.value;
      islesRoom.value = store.getString('islesRoom') ?? islesRoom.value;
      board3d.value = store.getBool('board3dOn') ?? board3d.value;
      botSpeed.value = store.getString('botSpeed') ?? botSpeed.value;
      hints.value = store.getBool('hints') ?? hints.value;
      calm.value = store.getBool('calm') ?? calm.value;
      batterySaver.value = store.getBool('batterySaver') ?? batterySaver.value;
      numbers.value = store.getString('numbers') ?? numbers.value;
      termsAccepted.value = store.getString('termsAccepted') ?? termsAccepted.value;
      name.addListener(() => store.setString('name', name.value));
      sound.addListener(() => store.setBool('sound', sound.value));
      music.addListener(() => store.setBool('music', music.value));
      botLevel.addListener(() => store.setString('botLevel', botLevel.value));
      soloPlayers.addListener(() => store.setInt('soloPlayers', soloPlayers.value));
      tutorialDone.addListener(() => store.setBool('tutorialDone', tutorialDone.value));
      islesMatch.addListener(() => store.setString('islesMatch', islesMatch.value));
      islesRoom.addListener(() => store.setString('islesRoom', islesRoom.value));
      board3d.addListener(() => store.setBool('board3dOn', board3d.value));
      botSpeed.addListener(() => store.setString('botSpeed', botSpeed.value));
      hints.addListener(() => store.setBool('hints', hints.value));
      calm.addListener(() => store.setBool('calm', calm.value));
      batterySaver.addListener(() => store.setBool('batterySaver', batterySaver.value));
      numbers.addListener(() => store.setString('numbers', numbers.value));
      termsAccepted.addListener(() => store.setString('termsAccepted', termsAccepted.value));
    } on Object catch (e) {
      debugPrint('Settings are not saved on this device: $e');
    }
  }

  static String nameOr(String fallback) => name.value.trim().isEmpty ? fallback : name.value.trim();
}
