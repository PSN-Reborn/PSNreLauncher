import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

void main() {
  test('manual PUP installs through launcher service and survives rediscovery',
      () async {
    final rootPath = Platform.environment['PSN_FIRMWARE_TEST_ROOT'];
    final pupPath = Platform.environment['PSN_FIRMWARE_TEST_PUP'];
    if (!Platform.isWindows || rootPath == null || pupPath == null) {
      fail('Run via Firmware runtime verification on Windows with real PUP.');
    }
    final root = Directory(rootPath);
    final service = Rpcs3Service(root: root);
    expect(service.executable, isNotNull);
    expect(await service.hasFirmware(), isFalse);
    final selected =
        await File(pupPath).copy('${root.path}/PS3 firmware 测试.PUP');
    addTearDown(() => selected.delete());
    await service.installFirmware(selected);
    expect(await service.hasFirmware(), isTrue);
    expect(await Rpcs3Service(root: root).hasFirmware(), isTrue);
    final version = await service.firmwareVersionFile.readAsString();
    final invalid = File('${root.path}/invalid.PUP');
    await invalid.writeAsString('Not firmware');
    addTearDown(() => invalid.delete());
    await expectLater(service.installFirmware(invalid), throwsFormatException);
    expect(await service.firmwareVersionFile.readAsString(), version);
  }, timeout: const Timeout(Duration(minutes: 12)));
}
