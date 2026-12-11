import 'dart:io';

import 'package:crypto/crypto.dart';

class Rpcs3UpdateService {
  static final archiveName = RegExp(r'_win64_[^/]+\.(7z|zip)$');

  static Future<void> verifyArchive(File archive, String digest) async {
    if (!archiveName.hasMatch(archive.uri.pathSegments.last)) {
      throw const FormatException('RPCS3 update is not a Windows x64 archive.');
    }
    if (!RegExp(r'^[0-9a-f]{64}$', caseSensitive: false).hasMatch(digest)) {
      throw const FormatException('RPCS3 update digest is invalid.');
    }
    final actual = await sha256.bind(archive.openRead()).first;
    if (actual.toString() != digest.toLowerCase()) {
      throw const FormatException('RPCS3 update checksum mismatch.');
    }
  }
}
