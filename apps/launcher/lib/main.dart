import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_ui/shared_ui.dart';

import 'services/rpcs3_service.dart';
import 'services/settings_service.dart';
import 'services/game_library_service.dart';
import 'services/download_queue.dart';
import 'downloads_page.dart';
import 'firmware_page.dart';
import 'services/update_service.dart';
import 'services/iso_import_service.dart';
import 'services/rpcs3_update_service.dart';

final settingsProvider = Provider<SettingsService>((ref) {
  throw StateError('Settings provider was not initialized.');
});

final rpcs3Provider = Provider<Rpcs3Service>((ref) => Rpcs3Service());
final downloadQueueProvider = Provider<DownloadQueue>((ref) {
  final queue =
      DownloadQueue(preferences: ref.read(settingsProvider).preferences);
  ref.onDispose(queue.dispose);
  return queue;
});
final statusProvider = FutureProvider<Rpcs3Status>(
  (ref) => ref.watch(rpcs3Provider).inspect(),
);
final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWithValue(SettingsService(preferences)),
      ],
      child: const PsnApp(),
    ),
  );
}

class PsnApp extends ConsumerStatefulWidget {
  const PsnApp({super.key});

  @override
  ConsumerState<PsnApp> createState() => _PsnAppState();
}

class _PsnAppState extends ConsumerState<PsnApp> {
  late ThemeMode themeMode;
  late final router = GoRouter(
      initialLocation:
          ref.read(settingsProvider).setupComplete ? '/' : '/setup',
      routes: [
        GoRoute(path: '/', builder: (_, __) => const Shell()),
        GoRoute(path: '/setup', builder: (_, __) => const SetupPage()),
      ]);

  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    themeMode = _themeMode(ref.read(settingsProvider).themeMode);
  }

  static ThemeMode _themeMode(String value) {
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'PSN Reborn',
      theme: psnTheme(Brightness.light),
      darkTheme: psnTheme(Brightness.dark),
      themeMode: themeMode,
      routerConfig: router,
    );
  }

  Future<void> setThemeMode(String value) async {
    await ref.read(settingsProvider).setThemeMode(value);
    if (mounted) setState(() => themeMode = _themeMode(value));
  }
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const HomePage(),
      const LibraryPage(),
      DownloadsPage(queue: ref.watch(downloadQueueProvider)),
      const SetupPage(),
      const SettingsPage(),
    ];
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: selectedIndex,
            onDestinationSelected: (index) =>
                setState(() => selectedIndex = index),
            labelType: NavigationRailLabelType.all,
            leading: Padding(
                padding: const EdgeInsets.all(16),
                child: Image.asset('assets/psn_reborn_logo.png',
                    width: 48, height: 48, semanticLabel: 'PSN Reborn')),
            destinations: const [
              NavigationRailDestination(
                  icon: Icon(Icons.home_rounded), label: Text('Home')),
              NavigationRailDestination(
                  icon: Icon(Icons.sports_esports_rounded),
                  label: Text('Games')),
              NavigationRailDestination(
                  icon: Icon(Icons.download_rounded), label: Text('Downloads')),
              NavigationRailDestination(
                  icon: Icon(Icons.system_update_rounded),
                  label: Text('Firmware')),
              NavigationRailDestination(
                  icon: Icon(Icons.settings_rounded), label: Text('Settings')),
            ],
          ),
          Expanded(child: IndexedStack(index: selectedIndex, children: pages)),
        ],
      ),
    );
  }
}

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(statusProvider);
    return Padding(
      padding: const EdgeInsets.all(40),
      child: ListView(
        children: [
          Text('PSN Reborn',
              style: Theme.of(context)
                  .textTheme
                  .displaySmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text('Your PlayStation 3 experience starts here.',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 32),
          if (status.asData?.value.firmwareInstalled == false)
            ExpressiveCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Set up your PS3 firmware',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                      'Download firmware from Sony and install it before playing. '
                      'Already have PS3UPDAT.PUP? You can select it instead.'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => context.push('/setup'),
                    icon: const Icon(Icons.system_update_rounded),
                    label: const Text('Download & install firmware'),
                  ),
                ],
              ),
            ),
          ExpressiveCard(
              child:
                  _StatusCard(status: status, rpcs3: ref.read(rpcs3Provider))),
          const SizedBox(height: 16),
          const _UpdateCard(),
        ],
      ),
    );
  }
}

class _UpdateCard extends ConsumerStatefulWidget {
  const _UpdateCard();

  @override
  ConsumerState<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends ConsumerState<_UpdateCard> {
  ReleaseInfo? release;
  DownloadTask? task;
  String? message;
  bool checking = false;
  bool applying = false;

  Future<void> check() async {
    setState(() {
      checking = true;
      message = null;
    });
    try {
      final result =
          await ref.read(updateServiceProvider).latestLauncherRelease(
                currentVersion: '0.1.0',
              );
      if (!mounted) return;
      setState(() {
        release = result;
        message = result == null ? 'PSN Reborn is up to date.' : null;
      });
    } catch (error) {
      if (mounted) setState(() => message = 'Update check failed: $error');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> downloadAndApply() async {
    final info = release;
    if (info == null || applying) return;
    setState(() => applying = true);
    try {
      final target = File(Platform.resolvedExecutable).parent.path;
      if (!await File('$target/installation.json').exists()) {
        throw StateError(
            'Portable installations require manual ZIP replacement.');
      }
      final directory = await getApplicationSupportDirectory();
      if (!mounted) return;
      final destination = File(
        '${directory.path}/updates/${DateTime.now().microsecondsSinceEpoch}/PSN-Reborn-Setup-x64.exe',
      );
      final next =
          ref.read(downloadQueueProvider).enqueue(info.assetUrl, destination);
      setState(() => task = next);
      await next.finished;
      if (!mounted) return;
      if (next.state != DownloadState.completed) {
        setState(() =>
            message = 'Update download ${next.state.name}: ${next.error}');
        return;
      }
      await UpdateService.verifyInstaller(destination, info.digest);
      if (!mounted) return;
      await Process.start(
          destination.path, ['--upgrade-after-exit', target, '$pid'],
          mode: ProcessStartMode.detached);
      exit(0);
    } catch (error) {
      if (mounted) setState(() => message = 'Update failed: $error');
    } finally {
      if (mounted) setState(() => applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTask = task;
    return ExpressiveCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Updates', style: Theme.of(context).textTheme.titleLarge),
        Text(release == null
            ? 'Check launcher updates from GitHub Releases.'
            : 'Version ${release!.version} available.'),
        if (currentTask?.state == DownloadState.downloading)
          LinearProgressIndicator(value: currentTask?.progress?.fraction),
        if (message != null) SelectableText(message!),
        Wrap(spacing: 12, children: [
          FilledButton.tonal(
            onPressed: checking || applying ? null : check,
            child: Text(checking ? 'Checking…' : 'Check for updates'),
          ),
          if (release != null)
            FilledButton(
              onPressed: applying ? null : downloadAndApply,
              child: const Text('Download & apply update'),
            ),
        ]),
      ]),
    );
  }
}

class _Rpcs3UpdateCard extends ConsumerStatefulWidget {
  const _Rpcs3UpdateCard();

  @override
  ConsumerState<_Rpcs3UpdateCard> createState() => _Rpcs3UpdateCardState();
}

class _Rpcs3UpdateCardState extends ConsumerState<_Rpcs3UpdateCard> {
  Rpcs3ReleaseInfo? release;
  bool busy = false;
  String? message;

  Future<void> check() async {
    setState(() => busy = true);
    try {
      final status = await ref.read(rpcs3Provider).inspect();
      final found = await ref.read(updateServiceProvider).latestRpcs3Release(
            currentVersion: status.version,
          );
      if (mounted) {
        setState(() {
          release = found;
          message = found == null
              ? 'RPCS3 is up to date.'
              : 'Available: ${found.version}';
        });
      }
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply() async {
    final info = release;
    if (info == null || busy) return;
    final emulator = ref.read(rpcs3Provider);
    final queue = ref.read(downloadQueueProvider);
    setState(() {
      busy = true;
      message =
          'Downloading RPCS3. Progress and cancellation are in Downloads.';
    });
    try {
      final support = await getApplicationSupportDirectory();
      final archive = File(
          '${support.path}/updates/${DateTime.now().microsecondsSinceEpoch}/${info.assetUrl.pathSegments.last}');
      final task = queue.enqueue(info.assetUrl, archive);
      await task.finished;
      if (task.state != DownloadState.completed) {
        throw StateError('Download ${task.state.name}: ${task.error}');
      }
      if (mounted)
        setState(() => message = 'Applying RPCS3 update. Keep launcher open.');
      final output =
          await emulator.withExclusiveAccess(() => Rpcs3UpdateService.apply(
                archive: archive,
                emulator: emulator.emulatorDirectory,
                digest: info.digest,
                version: info.version,
              ));
      ref.invalidate(statusProvider);
      if (mounted)
        setState(() {
          message = output;
          release = null;
        });
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpressiveCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('RPCS3 updates', style: Theme.of(context).textTheme.titleLarge),
          const Text(
              'Close RPCS3 before updating. Original installation is retained as a backup. Requires 7-Zip on PATH.'),
          if (busy) const LinearProgressIndicator(),
          if (message != null) SelectableText(message!),
          Wrap(spacing: 12, children: [
            FilledButton.tonal(
                onPressed: busy ? null : check,
                child: const Text('Check RPCS3 updates')),
            if (release != null)
              FilledButton(
                  onPressed: busy ? null : apply,
                  child: const Text('Download & apply RPCS3')),
          ]),
        ]),
      );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status, required this.rpcs3});
  final AsyncValue<Rpcs3Status> status;
  final Rpcs3Service rpcs3;

  @override
  Widget build(BuildContext context) {
    return status.when(
      loading: () => const LinearProgressIndicator(),
      error: (error, _) => Text('Unable to inspect RPCS3: $error'),
      data: (value) => Row(
        children: [
          const BrandMark(),
          const SizedBox(width: 20),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value.available ? 'RPCS3 ready' : 'RPCS3 unavailable',
                  style: Theme.of(context).textTheme.titleLarge),
              Text(value.version ?? 'Bundled emulator not detected'),
              Text(value.firmwareInstalled
                  ? 'Firmware installed'
                  : 'Firmware setup required'),
            ]),
          ),
          FilledButton.icon(
            onPressed: value.available ? () async => rpcs3.launch() : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Open RPCS3'),
          ),
        ],
      ),
    );
  }
}

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final roots = <Directory>[];
  List<GameEntry> games = [];
  bool scanning = false;
  bool playing = false;
  bool importing = false;
  String? importMessage;
  String? error;

  @override
  void initState() {
    super.initState();
    roots.addAll(ref.read(settingsProvider).gameDirectories.map(Directory.new));
    refresh();
  }

  Future<void> play(GameEntry game) async {
    setState(() {
      playing = true;
      error = null;
    });
    try {
      await ref.read(rpcs3Provider).launch(game: game.path);
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    } finally {
      if (mounted) setState(() => playing = false);
    }
  }

  Future<void> addDirectory() async {
    final path = await FilePicker.platform.getDirectoryPath();
    if (path == null || !mounted) return;
    if (roots.any((root) => root.path == path)) return;
    try {
      await ref.read(settingsProvider).setGameDirectories([
        ...roots.map((root) => root.path),
        path,
      ]);
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
      return;
    }
    if (!mounted) return;
    roots.add(Directory(path));
    await refresh();
  }

  Future<void> refresh() async {
    setState(() => scanning = true);
    try {
      final emulator = ref.read(rpcs3Provider);
      final result = await GameLibraryService().scan([
        ...roots,
        Directory('${emulator.dataDirectory.path}/game'),
        Directory('${emulator.root.path}/games'),
      ]);
      if (mounted) setState(() => games = result);
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  Future<void> importFile() async {
    final selected = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pkg', 'iso', 'rap'],
    );
    final path = selected?.files.single.path;
    if (path == null || !mounted) return;
    setState(() {
      importing = true;
      error = null;
      importMessage = 'Importing…';
    });
    try {
      final file = File(path);
      final emulator = ref.read(rpcs3Provider);
      switch (path.split('.').last.toLowerCase()) {
        case 'pkg':
          setState(() => importMessage =
              'Complete installation in RPCS3, then close its window to refresh Games.');
          await emulator.installPackage(file);
          importMessage = 'RPCS3 closed. Installed games refreshed below.';
        case 'rap':
          await emulator.importLicense(file);
          importMessage = 'License added for RPCS3 user 00000001.';
        case 'iso':
          await IsoImportService()
              .importDisc(file, Directory('${emulator.root.path}/games'));
          importMessage = 'Disc imported. Games refreshed below.';
        default:
          throw const FormatException('Choose a PKG, ISO or RAP file.');
      }
      if (mounted) await refresh();
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = '$failure';
          importMessage = null;
        });
      }
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Games', style: Theme.of(context).textTheme.displaySmall),
          const Spacer(),
          IconButton(
              onPressed: scanning || importing ? null : refresh,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh'),
          FilledButton.icon(
              onPressed: scanning || importing ? null : addDirectory,
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('Add folder')),
          const SizedBox(width: 12),
          FilledButton.icon(
            onPressed: importing || playing || scanning ? null : importFile,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add PKG / ISO / RAP'),
          ),
        ]),
        const SizedBox(height: 24),
        const Text(
            'Add a game folder, install a PKG, import a decrypted ISO, or add a RAP license.'),
        if (scanning || importing) const LinearProgressIndicator(),
        if (importMessage != null) SelectableText(importMessage!),
        if (error != null) SelectableText(error!),
        Expanded(
          child: games.isEmpty
              ? const Center(
                  child: Text('No games found. Add an RPCS3 game directory.'))
              : ListView.builder(
                  itemCount: games.length,
                  itemBuilder: (context, index) {
                    final game = games[index];
                    return ExpressiveCard(
                        child: ListTile(
                            leading: const Icon(Icons.sports_esports_rounded),
                            title: Text(game.title),
                            trailing: FilledButton(
                              onPressed: playing || importing
                                  ? null
                                  : () => play(game),
                              child: const Text('Play'),
                            ),
                            subtitle:
                                Text('${game.titleId}\n${game.path.path}'),
                            isThreeLine: true));
                  },
                ),
        ),
      ]),
    );
  }
}

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return ListView(
      padding: const EdgeInsets.all(40),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.displaySmall),
        const SizedBox(height: 24),
        const _Rpcs3UpdateCard(),
        ExpressiveCard(
          child: ListTile(
            leading: const Icon(Icons.palette_rounded),
            title: const Text('Appearance'),
            subtitle: Text('Theme: ${settings.themeMode}'),
            trailing: DropdownButton<String>(
              value: settings.themeMode,
              items: const [
                DropdownMenuItem(value: 'system', child: Text('System')),
                DropdownMenuItem(value: 'light', child: Text('Light')),
                DropdownMenuItem(value: 'dark', child: Text('Dark')),
              ],
              onChanged: (value) async {
                if (value == null) return;
                final state = context.findAncestorStateOfType<_PsnAppState>();
                try {
                  await state?.setThemeMode(value);
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Could not save theme: $error')),
                    );
                  }
                }
              },
            ),
          ),
        ),
        ExpressiveCard(
          child: ListTile(
            leading: const Icon(Icons.memory_rounded),
            title: const Text('RPCS3 settings'),
            subtitle: const Text(
                'Open RPCS3, then choose Config for CPU, GPU, audio and controllers.'),
            onTap: () async {
              try {
                await ref.read(rpcs3Provider).launch();
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('$error')));
                }
              }
            },
          ),
        ),
        ExpressiveCard(
          child: ListTile(
            leading: const Icon(Icons.security_rounded),
            title: const Text('PS3 firmware'),
            subtitle: const Text('Open automatic or manual firmware setup'),
            onTap: () => context.push('/setup'),
          ),
        ),
      ],
    );
  }
}

class SetupPage extends ConsumerWidget {
  const SetupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FirmwarePage(
      queue: ref.watch(downloadQueueProvider),
      rpcs3: ref.watch(rpcs3Provider),
      onInstalled: () => ref.invalidate(statusProvider),
      onComplete: () async {
        if (!await ref.read(rpcs3Provider).hasFirmware()) {
          throw StateError('Install firmware before completing setup.');
        }
        await ref.read(settingsProvider).setSetupComplete(true);
        ref.invalidate(statusProvider);
        if (context.mounted) context.go('/');
      },
      onLater: () => context.go('/'),
    );
  }
}
