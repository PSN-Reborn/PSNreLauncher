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

  Future<T> withExclusiveAccess<T>(Future<T> Function() action) async {
    if (_busy) throw StateError('Close RPCS3 before updating.');
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }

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
    await _run(game == null ? <String>[] : await gameArguments(game));
  }

  Future<void> installPackage(File file) async {
    final handle = await file.open();
    try {
      final magic = await handle.read(4);
      if (magic.length != 4 ||
          magic[0] != 0x7f ||
          magic[1] != 0x50 ||
          magic[2] != 0x4b ||
          magic[3] != 0x47) {
        throw const FormatException('Not a PS3 PKG package.');
      }
    } finally {
      await handle.close();
    }
    await _run(['--installpkg', file.absolute.path]);
  }

  Future<void> importLicense(File source) async {
    if (_busy) throw StateError('Close RPCS3 before importing licenses.');
    final name = source.uri.pathSegments.last;
    if (!RegExp(r'^[A-Za-z0-9_-]+\.rap$', caseSensitive: false)
            .hasMatch(name) ||
        await source.length() != 16) {
      throw const FormatException(
          'RAP licenses must contain exactly 16 bytes.');
    }
    final directory = Directory('${dataDirectory.path}/home/00000001/exdata');
    await directory.create(recursive: true);
    final target =
        File('${directory.path}/${name.substring(0, name.length - 4)}.rap');
    if (await target.exists()) {
      throw StateError('License already exists: $name');
    }
    await source.copy(target.path);
  }

  Future<void> _run(List<String> arguments) async {
    if (_busy) throw StateError('RPCS3 is already starting or running.');
    final exe = executable;
    if (exe == null) throw StateError('Bundled RPCS3 executable not found.');
    if (_busy) throw StateError('RPCS3 is already starting or running.');
    _busy = true;
    try {
      await Directory('${exe.parent.path}/log').create(recursive: true);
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
      await Directory('${exe.parent.path}/log').create(recursive: true);
      final process = await Process.start(
        exe.path,
        ['--headless', '--installfw', pup.absolute.path],
        workingDirectory: exe.parent.path,
        runInShell: false,
      );
      final output = Future.wait<void>([
        process.stdout.drain<void>(),
        process.stderr.drain<void>(),
      ]);
      late int code;
      try {
        code = await process.exitCode.timeout(const Duration(minutes: 10));
      } on TimeoutException {
        process.kill();
        await process.exitCode;
        throw StateError('Firmware installation exceeded ten minutes. '
            'RPCS3 was stopped. Check rpcs3/log/RPCS3.log before retrying.');
      } finally {
        await output;
      }
      if (code == -1073741515 || code == 3221225781) {
        throw StateError(
            'RPCS3 cannot start because a required DLL is missing. '
            'Install the current Vulkan runtime or GPU driver and Microsoft '
            'Visual C++ x64 Redistributable, then retry.');
      }
      final firmwareReady = await hasFirmware();
      final knownTeardown = code == -1073740791 || code == 3221226505;
      if ((!knownTeardown && code != 0) || !firmwareReady) {
        throw StateError(
          'Firmware installation could not be verified. '
          'RPCS3 exit code: $code. '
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
