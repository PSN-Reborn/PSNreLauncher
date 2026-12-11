import 'dart:async';
import 'dart:convert';
import 'dart:io';

class Rpcs3Status {
  const Rpcs3Status({
    required this.executable,
    required this.firmwareInstalled,
    this.version,
  });

  final File? executable;
  final bool firmwareInstalled;
  final String? version;
  bool get available => executable != null;
}

class Rpcs3Service {
  Rpcs3Service({Directory? root})
      : root = root ?? File(Platform.resolvedExecutable).parent;

  final Directory root;
  bool _busy = false;

  Directory get emulatorDirectory => Directory('${root.path}/rpcs3');
  Directory get dataDirectory =>
      Directory('${emulatorDirectory.path}/dev_hdd0');
  File get firmwareVersionFile =>
      File('${emulatorDirectory.path}/dev_flash/vsh/etc/version.txt');

  File? get executable {
    final candidate = File('${emulatorDirectory.path}/rpcs3.exe');
    return candidate.existsSync() ? candidate : null;
  }

  Future<bool> hasFirmware() async {
    final module = File(
      '${emulatorDirectory.path}/dev_flash/sys/external/liblv2.sprx',
    );
    if (!await firmwareVersionFile.exists() || !await module.exists()) {
      return false;
    }
    final version = await firmwareVersionFile.readAsString();
    return RegExp(r'release:\d{2}\.\d{4}:').hasMatch(version) &&
        await module.length() > 0;
  }

  Future<Rpcs3Status> inspect() async {
    String? version;
    final manifest = File('${root.path}/rpcs3.json');
    if (await manifest.exists()) {
      final data =
          jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
      version = data['tag'] as String?;
    }
    return Rpcs3Status(
      executable: executable,
      firmwareInstalled: await hasFirmware(),
      version: version,
    );
  }

  Future<void> launch({Directory? game}) async {
    if (_busy) throw StateError('RPCS3 is already starting or running.');
    final exe = executable;
    if (exe == null) throw StateError('Bundled RPCS3 executable not found.');
    final arguments = game == null ? <String>[] : await gameArguments(game);
    if (_busy) throw StateError('RPCS3 is already starting or running.');
    _busy = true;
    try {
      final process = await Process.start(
        exe.path,
        arguments,
        workingDirectory: exe.parent.path,
      );
      await Future.wait<void>([
        process.stdout.drain<void>(),
        process.stderr.drain<void>(),
      ]);
      final code = await process.exitCode;
      if (code != 0) throw StateError('RPCS3 exited with code $code.');
    } finally {
      _busy = false;
    }
  }

  static Future<List<String>> gameArguments(Directory game) async {
    final boot = File('${game.absolute.path}/USRDIR/EBOOT.BIN');
    if (!await boot.exists()) {
      throw FileSystemException('Game executable not found', boot.path);
    }
    return [boot.path];
  }

  Future<void> installFirmware(File pup) async {
    if (_busy) throw StateError('Close RPCS3 before installing firmware.');
    final exe = executable;
    if (exe == null) throw StateError('Bundled RPCS3 executable not found.');
    await validateFirmware(pup);
    if (_busy) throw StateError('Close RPCS3 before installing firmware.');
    _busy = true;
    try {
      final result = await Process.run(
        exe.path,
        ['--headless', '--installfw', pup.absolute.path],
        workingDirectory: exe.parent.path,
      );
      if (result.exitCode != 0 || !await hasFirmware()) {
        throw StateError(
          'Firmware installation could not be verified. '
          'RPCS3 exit code: ${result.exitCode}. '
          'Use File > Install Firmware in RPCS3 for diagnostic details.',
        );
      }
    } finally {
      _busy = false;
    }
  }

  static Future<void> validateFirmware(File pup) async {
    final handle = await pup.open();
    try {
      final magic = await handle.read(8);
      if (ascii.decode(magic, allowInvalid: true) != 'SCEUF\x00\x00\x00') {
        throw const FormatException('Not a PS3 firmware PUP package.');
      }
      if (await handle.length() < 48) {
        throw const FormatException('Truncated PS3 firmware header.');
      }
    } finally {
      await handle.close();
    }
  }
}
