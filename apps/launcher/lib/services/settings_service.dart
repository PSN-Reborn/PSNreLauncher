import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  SettingsService(this.preferences);
  final SharedPreferences preferences;
  List<String> get gameDirectories =>
      List.unmodifiable(preferences.getStringList('game_directories') ?? []);

  Future<void> setGameDirectories(Iterable<String> paths) async {
    if (!await preferences.setStringList(
        'game_directories', paths.toSet().toList())) {
      throw StateError('Could not save game directories.');
    }
  }

  bool get setupComplete => preferences.getBool('setup_complete') ?? false;
  Future<void> setSetupComplete(bool value) async {
    if (!await preferences.setBool('setup_complete', value)) {
      throw StateError('Could not save setup preference.');
    }
  }

  String get themeMode => preferences.getString('theme_mode') ?? 'system';
  Future<void> setThemeMode(String value) async {
    if (!await preferences.setString('theme_mode', value)) {
      throw StateError('Could not save appearance preference.');
    }
  }
}
