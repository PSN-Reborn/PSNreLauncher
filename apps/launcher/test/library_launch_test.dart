import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';
import 'package:psn_reborn/services/settings_service.dart';

void main() {
  test('game roots survive new settings service and remove duplicates',
      () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await SettingsService(preferences)
        .setGameDirectories(['C:/Games', 'C:/Games']);
    expect(SettingsService(preferences).gameDirectories, ['C:/Games']);
    await SettingsService(preferences).setGameDirectories([]);
    expect(SettingsService(preferences).gameDirectories, isEmpty);
  });

  test(
      'game launch passes Unicode path as one argument and rejects missing boot',
      () async {
    final root = await Directory.systemTemp.createTemp('game launch ');
    addTearDown(() => root.delete(recursive: true));
    final game = Directory('${root.path}/测试 game');
    await expectLater(
        Rpcs3Service.gameArguments(game), throwsA(isA<FileSystemException>()));
    final boot = File('${game.path}/USRDIR/EBOOT.BIN');
    await boot.create(recursive: true);
    expect(await Rpcs3Service.gameArguments(game), [boot.absolute.path]);
  });
}
