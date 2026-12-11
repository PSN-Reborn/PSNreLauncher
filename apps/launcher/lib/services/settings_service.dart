import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  SettingsService(this.preferences);
  final SharedPreferences preferences;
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
