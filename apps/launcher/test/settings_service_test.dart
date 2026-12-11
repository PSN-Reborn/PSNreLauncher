import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('settings survive service recreation', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final first = SettingsService(preferences);
    expect(first.setupComplete, isFalse);
    expect(first.themeMode, 'system');
    await first.setThemeMode('light');
    await first.setSetupComplete(true);

    final reopened = SettingsService(preferences);
    expect(reopened.themeMode, 'light');
    expect(reopened.setupComplete, isTrue);
  });
}
