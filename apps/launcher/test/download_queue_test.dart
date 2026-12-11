import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/download_queue.dart';
import 'package:psn_reborn/services/download_service.dart';

class ControlledDownload extends DownloadService {
  final started = <Completer<File>>[];

  @override
  Future<File> download(
    Uri uri,
    File destination, {
    void Function(DownloadProgress progress)? onProgress,
    CancelToken? cancelToken,
  }) {
    final result = Completer<File>();
    started.add(result);
    unawaited(cancelToken!.whenCancel.then((error) {
      if (!result.isCompleted) result.completeError(error);
    }));
    return result.future;
  }
}

void main() {
  final uri = Uri.parse('https://example.invalid/test');

  test('queue drains tasks enqueued while a download is active', () async {
    final service = ControlledDownload();
    final queue = DownloadQueue(service: service);
    addTearDown(queue.dispose);
    final first = queue.enqueue(uri, File('first'));
    final second = queue.enqueue(uri, File('second'));
    expect(service.started.length, 1);
    service.started.first.complete(first.destination);
    await first.finished;
    expect(service.started.length, 2);
    service.started.last.complete(second.destination);
    await second.finished;
    expect(second.state, DownloadState.completed);
  });

  test('queued cancellation skips I/O and active cancellation permits retry',
      () async {
    final service = ControlledDownload();
    final queue = DownloadQueue(service: service);
    addTearDown(queue.dispose);
    final active = queue.enqueue(uri, File('active'));
    final pending = queue.enqueue(uri, File('pending'));
    queue.cancel(pending.id);
    queue.cancel(active.id);
    await active.finished;
    expect(active.state, DownloadState.cancelled);
    expect(pending.state, DownloadState.cancelled);
    expect(service.started.length, 1);
    queue.retry(active.id);
    service.started.last.complete(active.destination);
    await active.finished;
    expect(active.state, DownloadState.completed);
  });

  test('failed transfer preserves failure state until explicit retry',
      () async {
    final service = ControlledDownload();
    final queue = DownloadQueue(service: service);
    addTearDown(queue.dispose);
    final task = queue.enqueue(uri, File('failed'));
    await Future<void>.delayed(Duration.zero);
    service.started.single
        .completeError(const FileSystemException('Disk full'));
    await task.finished;
    expect(task.state, DownloadState.failed);
    expect(task.error, isA<FileSystemException>());
  });
}
