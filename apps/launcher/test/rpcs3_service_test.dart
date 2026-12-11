import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

void main() {
  test('does not report unavailable RPCS3 as ready', () async {
    final status = await Rpcs3Service(root: Directory.systemTemp).inspect();
    expect(status.available, isFalse);
    expect(status.firmwareInstalled, isFalse);
  });
}
