import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/main.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';
import 'package:psn_reborn/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ParityRpcs3Service extends Rpcs3Service {
  @override
  Future<Rpcs3Status> inspect() async =>
      const Rpcs3Status(executable: null, firmwareInstalled: false);

  @override
  Future<bool> hasFirmware() async => false;
}

void main() {
  testWidgets('capture archived launcher screens', (tester) async {
    Size viewport(String name) => Size(
          double.parse(Platform.environment['PSN_PARITY_${name}_WIDTH']!),
          double.parse(Platform.environment['PSN_PARITY_${name}_HEIGHT']!),
        );
    final output = Directory(Platform.environment['PSN_PARITY_SCREENSHOTS']!);
    final boundaryKey = GlobalKey();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport('DESKTOP');
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(() async {
      final font = File('${Platform.environment['WINDIR']}/Fonts/segoeui.ttf');
      final loader = FontLoader('Segoe UI Variable');
      loader.addFont(font.readAsBytes().then(ByteData.sublistView));
      await loader.load();
    });

    Future<void> capture(String page) async {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final boundary = boundaryKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final screenshot = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await output.create(recursive: true);
          return await File('${output.path}/Flutter-$page.png')
              .writeAsBytes(png.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      expect(screenshot, isNotNull);
    }

    SharedPreferences.setMockInitialValues({'theme_mode': 'light'});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(RepaintBoundary(
      key: boundaryKey,
      child: ProviderScope(
        overrides: [
          settingsProvider.overrideWithValue(SettingsService(preferences)),
          rpcs3Provider.overrideWithValue(ParityRpcs3Service()),
        ],
        child: const PsnApp(),
      ),
    ));
    await capture('setup');
    final defer = find.text('Set up later');
    await tester.ensureVisible(defer);
    await tester.tap(defer);
    await capture('home');

    final rail = find.byType(NavigationRail);
    for (final page in ['Games', 'Firmware', 'Downloads', 'Settings', 'Home']) {
      await tester.tap(find.descendant(of: rail, matching: find.text(page)));
      if (page != 'Home') await capture(page.toLowerCase());
    }
    tester.view.physicalSize = viewport('COMPACT');
    await capture('home-compact');
  });
}
