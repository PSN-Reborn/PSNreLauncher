import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

void main() {
  test('isolated launcher service comparison', () async {
    final root = Directory(Platform.environment['PSN_FIRMWARE_TEST_ROOT']!);
    final pup = File(Platform.environment['PSN_FIRMWARE_TEST_PUP']!);
    final report = Directory(Platform.environment['PSN_FIRMWARE_REPORT']!);
    await report.create(recursive: true);
    final service = Rpcs3Service(root: root);
    expect(await service.hasFirmware(), isFalse);
    Object? failure;
    try {
      await service.installFirmware(pup);
    } catch (error) {
      failure = error;
    }
    final detected = await Rpcs3Service(root: root).hasFirmware();
    await File('${report.path}/service-result.json').writeAsString(jsonEncode({
      'workingDirectory': service.emulatorDirectory.path,
      'arguments': ['--headless', '--installfw', pup.absolute.path],
      'error': failure?.toString(),
      'newServiceDetectsFirmware': detected,
      'versionText': await service.firmwareVersionFile.exists()
          ? await service.firmwareVersionFile.readAsString()
          : null,
      'note': 'Service rediscovery is not proof of fresh RPCS3 restart recognition.',
    }));
    if (failure != null) throw failure;
    expect(detected, isTrue);
  }, timeout: const Timeout(Duration(minutes: 12)));
}
