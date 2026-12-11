import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_ui/shared_ui.dart';
import 'services/rpcs3_service.dart';
import 'services/settings_service.dart';

final settingsProvider = Provider<SettingsService>((ref) => throw UnimplementedError());
final rpcs3Provider = Provider<Rpcs3Service>((ref) => Rpcs3Service());
final statusProvider = FutureProvider<Rpcs3Status>((ref) => ref.watch(rpcs3Provider).inspect());

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(overrides: [settingsProvider.overrideWithValue(SettingsService(prefs))], child: const PsnApp()));
}

class PsnApp extends StatelessWidget {
  const PsnApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(title: 'PSN Reborn', theme: psnTheme(Brightness.light), darkTheme: psnTheme(Brightness.dark), themeMode: ThemeMode.dark, routerConfig: GoRouter(initialLocation: '/', routes: [GoRoute(path: '/', builder: (_, __) => const Shell()), GoRoute(path: '/setup', builder: (_, __) => const SetupPage())]));
}

class Shell extends StatefulWidget { const Shell({super.key}); @override State<Shell> createState() => _ShellState(); }
class _ShellState extends State<Shell> {
  int index = 0;
  static const pages = [HomePage(), LibraryPage(), SettingsPage()];
  @override Widget build(BuildContext context) => Scaffold(body: Row(children: [NavigationRail(selectedIndex: index, onDestinationSelected: (value) => setState(() => index = value), labelType: NavigationRailLabelType.all, leading: const Padding(padding: EdgeInsets.all(16), child: BrandMark()), destinations: const [NavigationRailDestination(icon: Icon(Icons.home_rounded), label: Text('Home')), NavigationRailDestination(icon: Icon(Icons.grid_view_rounded), label: Text('Library')), NavigationRailDestination(icon: Icon(Icons.settings_rounded), label: Text('Settings'))]), Expanded(child: pages[index]) ]));
}

class HomePage extends ConsumerWidget { const HomePage({super.key}); @override Widget build(BuildContext context, WidgetRef ref) { final status = ref.watch(statusProvider); return Padding(padding: const EdgeInsets.all(40), child: ListView(children: [Text('PSN Reborn', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 8), Text('Your PlayStation 3 experience starts here.', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 32), ExpressiveCard(child: status.when(data: (value) => Row(children: [const BrandMark(), const SizedBox(width: 20), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value.available ? 'RPCS3 ready' : 'RPCS3 unavailable', style: Theme.of(context).textTheme.titleLarge), Text(value.version ?? 'Bundled emulator not detected'), Text(value.firmwareInstalled ? 'Firmware installed' : 'Firmware setup required') ])), FilledButton.icon(onPressed: value.available ? () async { await ref.read(rpcs3Provider).launch(); } : null, icon: const Icon(Icons.play_arrow_rounded), label: const Text('Play'))]), loading: () => const LinearProgressIndicator(), error: (error, _) => Text('Unable to inspect RPCS3: $error'))), const SizedBox(height: 24), ExpressiveCard(child: ListTile(leading: const Icon(Icons.download_rounded), title: const Text('Updates'), subtitle: const Text('Check launcher and RPCS3 releases in Settings.'), trailing: const Icon(Icons.chevron_right_rounded)))]); } }

class LibraryPage extends StatelessWidget { const LibraryPage({super.key}); @override Widget build(BuildContext context) => const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.library_music_rounded, size: 72), SizedBox(height: 16), Text('No games found'), Text('Add an RPCS3 game directory in Settings.') ])); }
class SettingsPage extends ConsumerWidget { const SettingsPage({super.key}); @override Widget build(BuildContext context, WidgetRef ref) => ListView(padding: const EdgeInsets.all(40), children: [Text('Settings', style: Theme.of(context).textTheme.displaySmall), const SizedBox(height: 24), ExpressiveCard(child: ListTile(leading: const Icon(Icons.memory_rounded), title: const Text('RPCS3 and firmware'), subtitle: const Text('Manage emulator, game directories, and firmware'), onTap: () => context.push('/setup'))), ExpressiveCard(child: SwitchListTile(value: Theme.of(context).brightness == Brightness.dark, onChanged: (_) {}, title: const Text('Dark appearance'), subtitle: const Text('Material You dark theme')))]); }
class SetupPage extends ConsumerWidget { const SetupPage({super.key}); @override Widget build(BuildContext context, WidgetRef ref) => Scaffold(appBar: AppBar(title: const Text('First-run setup')), body: Padding(padding: const EdgeInsets.all(40), child: ListView(children: [const BrandMark(size: 72), const SizedBox(height: 24), Text('Welcome to PSN Reborn', style: Theme.of(context).textTheme.displaySmall), const SizedBox(height: 8), const Text('Verify RPCS3, then install PS3 firmware from an official Sony source or a file you provide.'), const SizedBox(height: 32), ExpressiveCard(child: ListTile(leading: const Icon(Icons.download_rounded), title: const Text('Automatic installation'), subtitle: const Text('Download and install after you confirm the official source.'), onTap: () {})), ExpressiveCard(child: ListTile(leading: const Icon(Icons.folder_open_rounded), title: const Text('Manual installation'), subtitle: const Text('Choose an existing PS3UPDAT.PUP file.'), onTap: () {}))])); }
