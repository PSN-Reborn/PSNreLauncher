import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

void main() {
  test('RAP import preserves existing license and rejects invalid size',
      () async {
    final root = await Directory.systemTemp.createTemp('license-test-');
    addTearDown(() => root.delete(recursive: true));
    final service = Rpcs3Service(root: root);
    final source = File('${root.path}/EP0000-GAME_00.rap');
    await source.writeAsBytes(List.filled(16, 1));
    await service.importLicense(source);
    final target = File(
        '${root.path}/rpcs3/dev_hdd0/home/00000001/exdata/EP0000-GAME_00.rap');
    expect(await target.readAsBytes(), List.filled(16, 1));
    await source.writeAsBytes(List.filled(16, 2));
    await expectLater(service.importLicense(source), throwsStateError);
    expect(await target.readAsBytes(), List.filled(16, 1));
    await source.writeAsBytes([1]);
    await expectLater(service.importLicense(source), throwsFormatException);
  });
  test('invalid PKG is rejected before starting emulator', () async {
    final root = await Directory.systemTemp.createTemp('pkg-test-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/game.pkg');
    await file.writeAsString('not a package');
    await expectLater(
        Rpcs3Service(root: root).installPackage(file), throwsFormatException);
  });
}
