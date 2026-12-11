import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/game_library_service.dart';

void main() {
  test('rejects truncated metadata instead of inventing titles', () {
    expect(
      () => GameLibraryService.readSfo(Uint8List(12)),
      throwsFormatException,
    );
  });

  test('reads a bounded UTF-8 SFO entry', () {
    final bytes = Uint8List(48);
    final header = ByteData.sublistView(bytes);
    header.setUint32(0, 0x46535000, Endian.little);
    header.setUint32(8, 36, Endian.little);
    header.setUint32(12, 42, Endian.little);
    header.setUint32(16, 1, Endian.little);
    header.setUint16(22, 0x0204, Endian.little);
    header.setUint32(24, 6, Endian.little);
    bytes.setRange(36, 42, 'TITLE\x00'.codeUnits);
    bytes.setRange(42, 48, 'Hello\x00'.codeUnits);
    expect(GameLibraryService.readSfo(bytes), {'TITLE': 'Hello'});
    header.setUint32(24, 100, Endian.little);
    expect(() => GameLibraryService.readSfo(bytes), throwsFormatException);
  });
}
