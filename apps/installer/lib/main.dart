import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_ui/shared_ui.dart';

void main(List<String> arguments) {
  String? value(String flag) {
    final index = arguments.indexOf(flag);
    return index < 0 || index + 1 >= arguments.length
        ? null
        : arguments[index + 1];
  }

  runApp(MaterialApp(
    title: 'PSN Reborn Setup',
    theme: psnTheme(Brightness.dark),
    home: InstallerPage(
      engine: value('--engine'),
      uninstallDirectory: value('--uninstall'),
    ),
  ));
}

class InstallerPage extends StatefulWidget {
  const InstallerPage({super.key, this.engine, this.uninstallDirectory});

  final String? engine;
  final String? uninstallDirectory;

  @override
  State<InstallerPage> createState() => _InstallerPageState();
}

class _InstallerPageState extends State<InstallerPage> {
  late final destination = TextEditingController(
    text: widget.uninstallDirectory ??
        '${Platform.environment['LOCALAPPDATA']}\\Programs\\PSN Reborn',
  );
  bool desktop = true;
  bool startMenu = true;
  bool working = false;
  bool complete = false;
  int step = 0;
  double? progress;
  String operation = '';
  String? error;

  bool get uninstall => widget.uninstallDirectory != null;

  @override
  void dispose() {
    destination.dispose();
    super.dispose();
  }

  Future<void> execute() async {
    setState(() {
      working = true;
      error = null;
      operation =
          uninstall ? 'Removing application files' : 'Preparing payload';
    });
    try {
      final engine = widget.engine;
      if (engine == null || !await File(engine).exists()) {
        throw StateError('Open the complete PSN-Reborn-Setup-x64.exe package.');
      }
      final process = await Process.start(engine, [
        uninstall ? '--remove' : '--install',
        destination.text,
        if (!uninstall && desktop) '--desktop',
        if (!uninstall && startMenu) '--start-menu',
      ]);
      final errors = process.stderr.transform(utf8.decoder).join();
      await for (final line in process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        final data = jsonDecode(line) as Map<String, dynamic>;
        if (mounted) {
          setState(() {
            operation = data['operation'] as String;
            final total = data['total'] as int;
            progress = total == 0 ? null : (data['completed'] as int) / total;
          });
        }
      }
      final code = await process.exitCode;
      final details = await errors;
      if (code != 0) throw StateError('Setup failed ($code): $details');
      if (mounted) setState(() => complete = true);
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> launch() async {
    try {
      await Process.start(
        '${destination.text}\\psn_reborn.exe',
        [],
        workingDirectory: destination.text,
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !working,
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(48),
              children: [
                const BrandMark(size: 80),
                const SizedBox(height: 24),
                Text(
                  complete
                      ? (uninstall
                          ? 'PSN Reborn removed'
                          : 'PSN Reborn is ready!')
                      : (uninstall
                          ? 'Uninstall PSN Reborn'
                          : 'Welcome to PSN Reborn'),
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: 24),
                if (uninstall)
                  const Text(
                      'Removes unchanged application files and shortcuts. '
                      'Firmware, games, saves, settings and modified files stay.'),
                if (!uninstall && step == 0 && !complete)
                  const Text('Install launcher and bundled RPCS3. '
                      'Firmware and games are not included.'),
                if (!uninstall && step == 1 && !complete) ...[
                  TextField(
                    controller: destination,
                    enabled: !working,
                    decoration: const InputDecoration(
                        labelText: 'Installation directory'),
                  ),
                  SwitchListTile(
                    title: const Text('Desktop shortcut'),
                    value: desktop,
                    onChanged: working
                        ? null
                        : (value) => setState(() => desktop = value),
                  ),
                  SwitchListTile(
                    title: const Text('Start Menu shortcut'),
                    value: startMenu,
                    onChanged: working
                        ? null
                        : (value) => setState(() => startMenu = value),
                  ),
                ],
                if (!uninstall && step == 2 && !complete)
                  Text('Ready to install PSN Reborn 0.1.0 and bundled RPCS3\n'
                      '${destination.text}\n'
                      'Desktop: $desktop · Start Menu: $startMenu'),
                if (working) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: progress),
                  Text(operation),
                ],
                if (error != null) SelectableText(error!),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 16,
                  children: [
                    if (!complete && !working && (uninstall || step == 2))
                      FilledButton(
                        onPressed: execute,
                        child:
                            Text(uninstall ? 'Confirm uninstall' : 'Install'),
                      ),
                    if (!complete && !working && !uninstall && step < 2)
                      FilledButton(
                        onPressed: () => setState(() => step++),
                        child: Text(
                            step == 0 ? 'Get started' : 'Review installation'),
                      ),
                    if (complete && !uninstall)
                      FilledButton(
                          onPressed: launch,
                          child: const Text('Launch PSN Reborn')),
                    if (!working)
                      TextButton(
                        onPressed: () => exit(0),
                        child: Text(complete ? 'Finish' : 'Cancel'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
