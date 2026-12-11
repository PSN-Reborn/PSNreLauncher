import 'package:flutter/material.dart';
import 'package:shared_ui/shared_ui.dart';

void main() => runApp(const InstallerApp());

class InstallerApp extends StatelessWidget {
  const InstallerApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(title: 'PSN Reborn Setup', theme: psnTheme(Brightness.dark), home: const WelcomePage());
}

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Padding(padding: const EdgeInsets.all(48), child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [const BrandMark(size: 80), const SizedBox(height: 32), Text('Welcome to PSN Reborn', style: Theme.of(context).textTheme.displayMedium), const SizedBox(height: 12), Text('Your PlayStation 3 experience starts here.', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 40), ExpressiveCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Install launcher and bundled RPCS3', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 8), const Text('Choose destination and shortcuts in the next step. Firmware is never included in this package.'), const SizedBox(height: 24), FilledButton(onPressed: () {}, child: const Text('Get started'))]))]))));
}
