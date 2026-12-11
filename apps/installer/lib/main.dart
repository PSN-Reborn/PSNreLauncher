import 'package:flutter/material.dart';
import 'package:shared_ui/shared_ui.dart';

void main() => runApp(const InstallerApp());

class InstallerApp extends StatelessWidget {
  const InstallerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PSN Reborn Setup',
      theme: psnTheme(Brightness.dark),
      home: const WelcomePage(),
    );
  }
}

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.all(48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const BrandMark(size: 80),
                const SizedBox(height: 32),
                Text(
                  'PSN Reborn Setup',
                  style: Theme.of(context).textTheme.displayMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Installer engine integration is not available in this build.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
