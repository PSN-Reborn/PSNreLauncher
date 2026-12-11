import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/rpcs3_update_service.dart';

void main() {
  test('RPCS3 update rejects wrong archive digest before process start',
      () async {
    final root = await Directory.systemTemp.createTemp('rpcs3-update-');
    addTearDown(() => root.delete(recursive: true));
    final archive = File('${root.path}/rpcs3-v0_win64_msvc.7z');
    await archive.writeAsString('archive');
    final digest = sha256.convert('archive'.codeUnits).toString();
    await Rpcs3UpdateService.verifyArchive(archive, digest);
    await expectLater(
      Rpcs3UpdateService.verifyArchive(archive, '0' * 64),
      throwsFormatException,
    );
  });
}
