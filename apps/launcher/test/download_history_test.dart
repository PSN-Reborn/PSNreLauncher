import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:psn_reborn/services/download_queue.dart';
import 'package:psn_reborn/services/download_service.dart';

class CompletedDownload extends DownloadService {
  @override
  Future<File> download(Uri uri, File destination,
      {void Function(DownloadProgress)? onProgress,
      CancelToken? cancelToken}) async {
    return destination;
  }
}

void main() {
  test('completed history survives queue recreation without network I/O',
      () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final queue =
        DownloadQueue(preferences: preferences, service: CompletedDownload());
    final task = queue.enqueue(
        Uri.parse('https://example.org/file'), File('saved/file'));
    await task.finished;
    await queue.dispose();
    final restored = DownloadQueue(preferences: preferences);
    addTearDown(restored.dispose);
    expect(restored.tasks.single.state, DownloadState.completed);
    expect(restored.tasks.single.destination.path, 'saved/file');
    await restored.tasks.single.finished;
  });

  test('interrupted downloads require explicit retry after restart', () async {
    SharedPreferences.setMockInitialValues({
      'download_history': jsonEncode([
        {
          'uri': 'https://example.org/file',
          'destination': 'file',
          'state': 'downloading',
          'error': null
        },
      ])
    });
    final queue = DownloadQueue(
        preferences: await SharedPreferences.getInstance(),
        service: CompletedDownload());
    addTearDown(queue.dispose);
    expect(queue.tasks.single.state, DownloadState.cancelled);
    queue.retry(0);
    await queue.tasks.single.finished;
    await queue.flushHistory();
    expect(queue.tasks.single.state, DownloadState.completed);
  });

  test('corrupt history remains stored and reports restore error', () async {
    SharedPreferences.setMockInitialValues({'download_history': '{broken'});
    final preferences = await SharedPreferences.getInstance();
    final queue = DownloadQueue(preferences: preferences);
    await queue.dispose();
    expect(queue.historyError, contains('Could not restore'));
    expect(preferences.getString('download_history'), '{broken');
  });
}
