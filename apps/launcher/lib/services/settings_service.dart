import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  SettingsService(this.preferences);
  final SharedPreferences preferences;
  bool get setupComplete => preferences.getBool('setup_complete') ?? false;
  Future<void> setSetupComplete(bool value) => preferences.setBool('setup_complete', value);
  String get themeMode => preferences.getString('theme_mode') ?? 'system';
  Future<void> setThemeMode(String value) => preferences.setString('theme_mode', value);
}
