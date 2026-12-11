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

  static Future<Process> apply({
    required File archive,
    required Directory emulator,
    required String digest,
  }) async {
    await verifyArchive(archive, digest);
    final script = await rootBundle.loadString('assets/apply_rpcs3_update.ps1');
    final directory = await Directory.systemTemp.createTemp('psn-rpcs3-update-');
    final scriptFile = File('${directory.path}/apply.ps1');
    await scriptFile.writeAsString(script);
    final result = await Process.start('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      scriptFile.path,
      '-Archive',
      archive.absolute.path,
      '-Emulator',
      emulator.absolute.path,
    ]);
    result.exitCode.whenComplete(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    return result;
  }
}
