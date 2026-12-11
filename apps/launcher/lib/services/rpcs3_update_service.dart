import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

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

  static Future<String> apply({
    required File archive,
    required Directory emulator,
    required String digest,
    required String version,
  }) async {
    await verifyArchive(archive, digest);
    final temp = await Directory.systemTemp.createTemp('psn-rpcs3-update-');
    try {
      for (final name in [
        'apply_rpcs3_update.ps1',
        'write_rpcs3_manifest.ps1'
      ]) {
        final script = await rootBundle.loadString('assets/$name');
        await File('${temp.path}/$name').writeAsString(script);
      }
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        '${temp.path}/apply_rpcs3_update.ps1',
        '-Archive',
        archive.absolute.path,
        '-ExpectedSha256',
        digest,
        '-EmulatorDirectory',
        emulator.absolute.path,
      ]);
      if (result.exitCode != 0) {
        throw StateError('RPCS3 update failed: ${result.stderr}');
      }
      final metadata = File('${emulator.parent.path}/rpcs3.json');
      await metadata.writeAsString(
          jsonEncode({
            'tag': version,
            'sha256': digest,
            'name': archive.uri.pathSegments.last,
          }),
          flush: true);
      return result.stdout.toString();
    } finally {
      await temp.delete(recursive: true);
    }
  }
}
