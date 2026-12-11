import 'dart:convert';
import 'dart:io';

class IsoImportService {
  Future<Directory> importDisc(File source, Directory library) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('ISO import requires Windows.');
    }
    await library.create(recursive: true);
    final stage = await library.createTemp('disc-');
    try {
      final script = r'''
$ErrorActionPreference = 'Stop'
$image = $null
try {
  $existing = Get-DiskImage -ImagePath $env:PSN_ISO
  if ($existing.Attached) { throw 'ISO is already mounted. Eject it before importing.' }
  $image = Mount-DiskImage -ImagePath $env:PSN_ISO -Access ReadOnly -PassThru
  $volumes = @($image | Get-Volume | Where-Object DriveLetter)
  if ($volumes.Count -ne 1) { throw 'ISO must contain one readable volume.' }
  $root = "$($volumes[0].DriveLetter):\"
  $game = Join-Path $root 'PS3_GAME'
  if (!(Test-Path "$game/PARAM.SFO") -or !(Test-Path "$game/USRDIR/EBOOT.BIN")) {
    throw 'ISO has no readable PS3 game. Encrypted images must be decrypted before import.'
  }
  Copy-Item -LiteralPath $game -Destination $env:PSN_STAGE -Recurse
} finally {
  if ($image) { Dismount-DiskImage -ImagePath $env:PSN_ISO | Out-Null }
}
''';
      final encoded = base64Encode(
          script.codeUnits.expand((c) => [c & 255, c >> 8]).toList());
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        encoded
      ], environment: {
        'PSN_ISO': source.absolute.path,
        'PSN_STAGE': stage.absolute.path
      });
      if (result.exitCode != 0) {
        throw StateError('ISO import failed: ${result.stderr}');
      }
      return stage;
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    }
  }
}
