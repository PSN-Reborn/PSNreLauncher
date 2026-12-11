import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/update_service.dart';

void main() {
  test('installer verification rejects changed bytes and malformed digest',
      () async {
    final root = await Directory.systemTemp.createTemp('update-integrity-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/setup.exe');
    await file.writeAsString('abc');
    const digest =
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    await UpdateService.verifyInstaller(file, digest);
    await file.writeAsString('tampered');
    await expectLater(
        UpdateService.verifyInstaller(file, digest), throwsFormatException);
    await expectLater(
        UpdateService.verifyInstaller(file, ''), throwsFormatException);
  });
}
