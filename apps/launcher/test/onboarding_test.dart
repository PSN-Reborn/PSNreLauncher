import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/firmware_page.dart';
import 'package:psn_reborn/services/download_queue.dart';
import 'package:psn_reborn/services/rpcs3_service.dart';

void main() {
  testWidgets('setup requires detected firmware and permits explicit deferral',
      (tester) async {
    final root = await Directory.systemTemp.createTemp('onboarding-');
    final queue = DownloadQueue();
    addTearDown(() async {
      await queue.dispose();
      await root.delete(recursive: true);
    });
    var completed = false;
    var deferred = false;
    await tester.pumpWidget(MaterialApp(
        home: FirmwarePage(
      queue: queue,
      rpcs3: Rpcs3Service(root: root),
      onInstalled: () {},
      onComplete: () async {
        completed = true;
      },
      onLater: () {
        deferred = true;
      },
    )));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Finish setup'), 300);
    final finish = find.widgetWithText(FilledButton, 'Finish setup');
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    await tester.ensureVisible(find.text('Set up later'));
    await tester.tap(find.text('Set up later'));
    expect(deferred, isTrue);
    expect(completed, isFalse);
  });
}
