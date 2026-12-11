import 'dart:io';

class Rpcs3Status {
  const Rpcs3Status({required this.executable, required this.firmwareInstalled, this.version});
  final File? executable;
  final bool firmwareInstalled;
  final String? version;
  bool get available => executable != null;
}

class Rpcs3Service {
  Rpcs3Service({Directory? root}) : root = root ?? Directory.current;
  final Directory root;

  File? get executable {
    final candidates = <File>[
      File('${root.path}${Platform.pathSeparator}rpcs3${Platform.pathSeparator}rpcs3.exe'),
      File('${root.path}${Platform.pathSeparator}rpcs3.exe'),
    ];
    for (final candidate in candidates) {
      if (candidate.existsSync()) return candidate;
    }
    return null;
  }

  Directory get emulatorDirectory => executable?.parent ?? Directory('${root.path}${Platform.pathSeparator}rpcs3');
  Directory get dataDirectory => Directory('${emulatorDirectory.path}${Platform.pathSeparator}dev_hdd0');
  File get firmwareVersionFile => File('${emulatorDirectory.path}${Platform.pathSeparator}dev_flash${Platform.pathSeparator}vsh${Platform.pathSeparator}etc${Platform.pathSeparator}version.txt');

  Future<Rpcs3Status> inspect() async {
    final exe = executable;
    String? version;
    if (exe != null) {
      final result = await Process.run(exe.path, const ['--version']);
      if (result.exitCode == 0) version = result.stdout.toString().trim();
    }
    return Rpcs3Status(executable: exe, firmwareInstalled: firmwareVersionFile.existsSync(), version: version);
  }

  Future<Process> launch() {
    final exe = executable;
    if (exe == null) throw StateError('Bundled RPCS3 executable not found.');
    return Process.start(exe.path, const [], workingDirectory: exe.parent.path);
  }

  Future<ProcessResult> installFirmware(File pup) async {
    final exe = executable;
    if (exe == null) throw StateError('Bundled RPCS3 executable not found.');
    return Process.run(exe.path, ['--headless', '--installfw', pup.path], workingDirectory: exe.parent.path);
  }
}
