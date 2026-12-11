library shared_ui;

import 'package:flutter/material.dart';

ThemeData psnTheme(Brightness brightness,
    {Color seed = const Color(0xffcbb8ff)}) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: 'Segoe UI Variable',
    cardTheme: CardTheme(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        elevation: 0),
    inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(20))),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 52),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 24))),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 48});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(size * .32)),
        child: Icon(Icons.gamepad_rounded,
            size: size * .55,
            color: Theme.of(context).colorScheme.onPrimaryContainer),
      );
}

class ExpressiveCard extends StatelessWidget {
  const ExpressiveCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card(
      child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(24), child: child)));
}
