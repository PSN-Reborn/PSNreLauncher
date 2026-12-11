import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_ui/shared_ui.dart';

import 'services/download_queue.dart';
import 'services/firmware_source.dart';
import 'services/rpcs3_service.dart';

class FirmwarePage extends StatefulWidget {
  const FirmwarePage({
    super.key,
    required this.queue,
    required this.rpcs3,
    required this.onInstalled,
    required this.onComplete,
    required this.onLater,
  });

  final DownloadQueue queue;
  final Rpcs3Service rpcs3;
  final VoidCallback onInstalled;
  final Future<void> Function() onComplete;
  final VoidCallback onLater;

  @override
  State<FirmwarePage> createState() => _FirmwarePageState();
}

class _FirmwarePageState extends State<FirmwarePage> {
  bool busy = false;
  String? message;
  File? selected;
  DownloadTask? download;
  CancelToken? discovery;
  bool firmwareReady = false;

  @override
  void initState() {
    super.initState();
    checkFirmware();
  }

  Future<void> checkFirmware() async {
    try {
      final ready = await widget.rpcs3.hasFirmware();
      if (mounted) setState(() => firmwareReady = ready);
    } catch (error) {
      if (mounted) {
        setState(() => message = 'Firmware detection failed: $error');
      }
    }
  }

  Future<bool> confirmInstall() async {
    final installed = await widget.rpcs3.hasFirmware();
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(installed ? 'Replace firmware?' : 'Install firmware?'),
            content: Text(installed
                ? 'RPCS3 will replace existing firmware. Close RPCS3 first.'
                : 'Firmware will be installed into bundled RPCS3. Close RPCS3 first.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> automatic() => run(() async {
        if (!await confirmInstall()) return;
        discovery = CancelToken();
        setState(() => message = 'Checking Sony support page…');
        final uri = await FirmwareSource().resolve(cancelToken: discovery);
        final directory = await getApplicationSupportDirectory();
        final target = File(
          '${directory.path}/downloads/${DateTime.now().microsecondsSinceEpoch}/PS3UPDAT.PUP',
        );
        if (!mounted) return;
        final task = widget.queue.enqueue(uri, target);
        setState(() {
          download = task;
          message = 'Downloading from ${uri.host}';
        });
        await task.finished;
        if (task.state != DownloadState.completed) {
          throw StateError('Firmware download ${task.state.name}. '
              'Use manual selection or retry. ${task.error ?? ""}');
        }
        if (!mounted) return;
        selected = target;
        await install(target);
      });

  Future<void> install(File pup) async {
    setState(() => message =
        'Installing firmware in background. You can keep using PSN Reborn.');
    await widget.rpcs3.installFirmware(pup);
    widget.onInstalled();
    await checkFirmware();
    if (mounted) setState(() => message = 'Firmware installation verified.');
  }

  Future<void> choose() => run(() async {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pup'],
        );
        final path = result?.files.single.path;
        if (path == null) return;
        final file = File(path);
        await Rpcs3Service.validateFirmware(file);
        if (mounted) {
          setState(() {
            selected = file;
            message = 'Selected ${file.path}';
          });
        }
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Firmware setup')),
      body: ListView(
        padding: const EdgeInsets.all(40),
        children: [
          const BrandMark(size: 72),
          Text('Welcome to PSN Reborn',
              style: Theme.of(context).textTheme.displaySmall),
          const Text('Your PlayStation 3 experience starts here.'),
          const SizedBox(height: 24),
          ExpressiveCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Automatic installation'),
                const Text(
                    'Download using Sony’s official link, then install with RPCS3. '
                    'Sony may use HTTP, which does not protect against network tampering.'),
                FilledButton(
                  onPressed: busy ? null : automatic,
                  child: const Text('Download & Install Automatically'),
                ),
              ],
            ),
          ),
          ExpressiveCard(
            child: Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                FilledButton.tonal(
                  onPressed: busy ? null : choose,
                  child: const Text('Choose Firmware File'),
                ),
                FilledButton(
                  onPressed: busy || selected == null
                      ? null
                      : () => run(() async {
                            if (await confirmInstall()) {
                              await install(selected!);
                            }
                          }),
                  child: const Text('Install Selected Firmware'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                            setState(() => message =
                                'In RPCS3: File > Install Firmware > select PS3UPDAT.PUP.');
                            await widget.rpcs3.launch();
                            widget.onInstalled();
                            await checkFirmware();
                          }),
                  child: const Text('Open RPCS3 Firmware Installer'),
                ),
              ],
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (download != null)
            StreamBuilder<List<DownloadTask>>(
              stream: widget.queue.changes,
              builder: (context, snapshot) {
                final task = download!;
                return Column(children: [
                  Text('Download: ${task.state.name}'),
                  if (task.state == DownloadState.downloading) ...[
                    LinearProgressIndicator(value: task.progress?.fraction),
                    Text('${task.progress?.received ?? 0} bytes downloaded'),
                    TextButton(
                      onPressed: () => widget.queue.cancel(task.id),
                      child: const Text('Cancel download'),
                    ),
                  ],
                ]);
              },
            ),
          if (message != null) SelectableText(message!),
          const SizedBox(height: 24),
          Text(firmwareReady
              ? 'Installed firmware detected.'
              : 'Firmware is required to play games.'),
          Wrap(spacing: 16, children: [
            FilledButton(
              onPressed:
                  busy || !firmwareReady ? null : () => run(widget.onComplete),
              child: const Text('Finish setup'),
            ),
            TextButton(
              onPressed: busy ? null : widget.onLater,
              child: const Text('Set up later'),
            ),
          ]),
        ],
      ),
    );
  }
}
