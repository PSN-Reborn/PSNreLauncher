import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/firmware_page.dart';
import 'package:psn_reborn/services/download_queue.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

class MissingFirmwareService extends Rpcs3Service {
  @override
  Future<bool> hasFirmware() async => false;
}

class InstalledFirmwareService extends Rpcs3Service {
  @override
  Future<bool> hasFirmware() async => true;
}

void main() {
  testWidgets('detected firmware enables setup completion', (tester) async {
    final queue = DownloadQueue();
    addTearDown(() => tester.runAsync(queue.dispose));
    var completed = false;
    await tester.pumpWidget(MaterialApp(
      home: FirmwarePage(
        queue: queue,
        rpcs3: InstalledFirmwareService(),
        onInstalled: () => fail('No installation should run during detection.'),
        onComplete: () async {
          completed = true;
        },
        onLater: () => fail('Completion must not defer setup.'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    final finish = find.widgetWithText(FilledButton, 'Finish setup');
    await tester.ensureVisible(finish);
    await tester.tap(finish);
    await tester.pump(const Duration(milliseconds: 100));
    expect(completed, isTrue);
  });
  testWidgets('setup requires detected firmware and permits explicit deferral',
      (tester) async {
    final queue = DownloadQueue();
    addTearDown(() => tester.runAsync(queue.dispose));
    var completed = false;
    var deferred = false;
    await tester.pumpWidget(MaterialApp(
        home: FirmwarePage(
      queue: queue,
      rpcs3: MissingFirmwareService(),
      onInstalled: () {},
      onComplete: () async {
        completed = true;
      },
      onLater: () {
        deferred = true;
      },
    )));
    await tester.pump(const Duration(milliseconds: 100));
    final finish = find.widgetWithText(FilledButton, 'Finish setup');
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    await tester.ensureVisible(find.text('Set up later'));
    await tester.tap(find.text('Set up later'));
    expect(deferred, isTrue);
    expect(completed, isFalse);
  });
}
