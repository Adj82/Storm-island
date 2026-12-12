import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings and saved state kept on the device between visits.
abstract final class Prefs {
  static final sound = ValueNotifier<bool>(true);
  static final name = ValueNotifier<String>('');

  /// The unfinished pass & play match, as JSON (empty when there is none).
  static final islesMatch = ValueNotifier<String>('');

  /// The code of the online room this device last sat in, to rejoin after a refresh.
  static final islesRoom = ValueNotifier<String>('');

  static SharedPreferences? _store;

  static Future<void> load() async {
    if (_store != null) return;
    try {
      final store = await SharedPreferences.getInstance();
      _store = store;
      name.value = store.getString('name') ?? name.value;
      sound.value = store.getBool('sound') ?? sound.value;
      islesMatch.value = store.getString('islesMatch') ?? islesMatch.value;
      islesRoom.value = store.getString('islesRoom') ?? islesRoom.value;
      name.addListener(() => store.setString('name', name.value));
      sound.addListener(() => store.setBool('sound', sound.value));
      islesMatch.addListener(() => store.setString('islesMatch', islesMatch.value));
      islesRoom.addListener(() => store.setString('islesRoom', islesRoom.value));
    } on Object catch (e) {
      debugPrint('Settings are not saved on this device: $e');
    }
  }

  static String nameOr(String fallback) => name.value.trim().isEmpty ? fallback : name.value.trim();
}
