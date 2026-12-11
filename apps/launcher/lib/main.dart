import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_ui/shared_ui.dart';

import 'services/rpcs3_service.dart';
import 'services/settings_service.dart';

final settingsProvider = Provider<SettingsService>((ref) {
  throw StateError('Settings provider was not initialized.');
});

final rpcs3Provider = Provider<Rpcs3Service>((ref) => Rpcs3Service());
final statusProvider = FutureProvider<Rpcs3Status>(
  (ref) => ref.watch(rpcs3Provider).inspect(),
);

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

class PsnApp extends StatelessWidget {
  const PsnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'PSN Reborn',
      theme: psnTheme(Brightness.light),
      darkTheme: psnTheme(Brightness.dark),
      themeMode: ThemeMode.dark,
      routerConfig: GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Shell()),
          GoRoute(path: '/setup', builder: (_, __) => const SetupPage()),
        ],
      ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const pages = [HomePage(), LibraryPage(), SettingsPage()];
  int selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: selectedIndex,
            onDestinationSelected: (index) =>
                setState(() => selectedIndex = index),
            labelType: NavigationRailLabelType.all,
            leading:
                const Padding(padding: EdgeInsets.all(16), child: BrandMark()),
            destinations: const [
              NavigationRailDestination(
                  icon: Icon(Icons.home_rounded), label: Text('Home')),
              NavigationRailDestination(
                  icon: Icon(Icons.grid_view_rounded), label: Text('Library')),
              NavigationRailDestination(
                  icon: Icon(Icons.settings_rounded), label: Text('Settings')),
            ],
          ),
          Expanded(child: pages[selectedIndex]),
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
          ExpressiveCard(
              child:
                  _StatusCard(status: status, rpcs3: ref.read(rpcs3Provider))),
        ],
      ),
    );
  }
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
            label: const Text('Play'),
          ),
        ],
      ),
    );
  }
}

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.library_music_rounded, size: 72),
        SizedBox(height: 16),
        Text('No games found'),
        Text('Add an RPCS3 game directory in Settings.'),
      ]),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(40),
      children: [
        Text('Settings', style: Theme.of(context).textTheme.displaySmall),
        const SizedBox(height: 24),
        ExpressiveCard(
          child: ListTile(
            leading: const Icon(Icons.memory_rounded),
            title: const Text('RPCS3 and firmware'),
            subtitle:
                const Text('Manage emulator, game directories, and firmware'),
            onTap: () => context.push('/setup'),
          ),
        ),
      ],
    );
  }
}

class SetupPage extends ConsumerStatefulWidget {
  const SetupPage({super.key});

  @override
  ConsumerState<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends ConsumerState<SetupPage> {
  String? message;
  bool installing = false;

  Future<void> chooseFirmware() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = result?.files.single.path;
    if (path == null) return;
    if (!path.toLowerCase().endsWith('ps3updat.pup')) {
      setState(() => message = 'Select a file named PS3UPDAT.PUP.');
      return;
    }
    setState(() {
      installing = true;
      message = 'Installing firmware…';
    });
    try {
      await ref.read(rpcs3Provider).installFirmware(File(path));
      if (!mounted) return;
      setState(() => message = 'Firmware installation verified.');
      ref.invalidate(statusProvider);
    } catch (error) {
      if (mounted) setState(() => message = error.toString());
    } finally {
      if (mounted) setState(() => installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('First-run setup')),
      body: Padding(
        padding: const EdgeInsets.all(40),
        child: ListView(children: [
          const BrandMark(size: 72),
          const SizedBox(height: 24),
          Text('Welcome to PSN Reborn',
              style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: 8),
          const Text(
              'Install PS3 firmware from a file you provide. Firmware is never bundled.'),
          const SizedBox(height: 32),
          ExpressiveCard(
              child: ListTile(
                  leading: const Icon(Icons.folder_open_rounded),
                  title: const Text('Install firmware manually'),
                  subtitle:
                      const Text('Choose PS3UPDAT.PUP and pass it to RPCS3.'),
                  trailing: FilledButton(
                      onPressed: installing ? null : chooseFirmware,
                      child: const Text('Choose file')))),
          if (message != null)
            Padding(
                padding: const EdgeInsets.only(top: 20), child: Text(message!)),
        ]),
      ),
    );
  }
}
