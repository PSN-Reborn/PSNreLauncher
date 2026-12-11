import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

void main() {
  late Directory root;
  late Rpcs3Service service;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('psn-reborn-test-');
    service = Rpcs3Service(root: root);
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('missing emulator is unavailable without invoking a process', () async {
    final status = await service.inspect();
    expect(status.available, isFalse);
    expect(status.firmwareInstalled, isFalse);
  });

  test('discovers bundled executable under supplied application root', () async {
    final executable = File('${root.path}/rpcs3/rpcs3.exe');
    await executable.create(recursive: true);
    expect(service.executable?.path, executable.path);
  });

  test('license files cannot be mistaken for firmware', () async {
    final license = File(
      '${root.path}/rpcs3/dev_hdd0/home/00000001/exdata/example.rap',
    );
    await license.create(recursive: true);
    await license.writeAsString('unrelated data');
    expect(await service.hasFirmware(), isFalse);
  });

  test('partial firmware is not accepted', () async {
    await service.firmwareVersionFile.create(recursive: true);
    await service.firmwareVersionFile.writeAsString('release:04.9200:\n');
    expect(await service.hasFirmware(), isFalse);
  });

  test('firmware requires version metadata and a nonempty module', () async {
    await service.firmwareVersionFile.create(recursive: true);
    await service.firmwareVersionFile.writeAsString('release:04.9200:\n');
    final module = File(
      '${root.path}/rpcs3/dev_flash/sys/external/liblv2.sprx',
    );
    await module.create(recursive: true);
    expect(await service.hasFirmware(), isFalse);
    await module.writeAsBytes([0x53, 0x43, 0x45]);
    expect(await service.hasFirmware(), isTrue);
  });

  test('rejects renamed non-PUP files before starting RPCS3', () async {
    final pup = File('${root.path}/PS3UPDAT.PUP');
    await pup.writeAsString('<html>download failed</html>');
    await expectLater(
      Rpcs3Service.validateFirmware(pup),
      throwsFormatException,
    );
  });
}
