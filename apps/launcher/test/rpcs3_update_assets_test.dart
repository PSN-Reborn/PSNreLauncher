import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled updater scripts match Windows CI transaction scripts',
      () async {
    for (final name in [
      'apply_rpcs3_update.ps1',
      'write_rpcs3_manifest.ps1',
    ]) {
      final asset = await rootBundle.loadString('assets/$name');
      final tested = await File('../../scripts/$name').readAsString();
      expect(asset.replaceAll('\r\n', '\n'), tested.replaceAll('\r\n', '\n'),
          reason: name);
    }
  });
}
