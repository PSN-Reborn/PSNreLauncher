import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import 'download_service.dart';

enum DownloadState { queued, downloading, completed, cancelled, failed }

class DownloadTask {
  DownloadTask(
      {required this.id, required this.uri, required this.destination});

  final int id;
  final Uri uri;
  final File destination;
  DownloadState state = DownloadState.queued;
  DownloadProgress? progress;
  Object? error;
  CancelToken? cancelToken;
  Completer<void> _finished = Completer<void>();

  Future<void> get finished => _finished.future;
}

class DownloadQueue {
  DownloadQueue({DownloadService? service})
      : service = service ?? DownloadService();

  final DownloadService service;
  final _tasks = <DownloadTask>[];
  final _changes = StreamController<List<DownloadTask>>.broadcast();
  bool _running = false;
  bool _disposed = false;
  Future<void>? _worker;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  Stream<List<DownloadTask>> get changes => _changes.stream;

  DownloadTask enqueue(Uri uri, File destination) {
    if (_disposed) throw StateError('Download queue has been disposed.');
    if (_tasks.any((task) =>
        task.destination.absolute.path == destination.absolute.path &&
        (task.state == DownloadState.queued ||
            task.state == DownloadState.downloading))) {
      throw StateError('A download already targets this file.');
    }
    final task = DownloadTask(
      id: _tasks.length,
      uri: uri,
      destination: destination,
    );
    _tasks.add(task);
    _publish();
    _start();
    return task;
  }

  void cancel(int id) {
    final task = _tasks[id];
    if (task.state == DownloadState.downloading) {
      task.cancelToken!.cancel('Cancelled by user');
    } else if (task.state == DownloadState.queued) {
      task.state = DownloadState.cancelled;
      task._finished.complete();
      _publish();
    }
  }

  void retry(int id) {
    if (_disposed) throw StateError('Download queue has been disposed.');
    final task = _tasks[id];
    if (task.state != DownloadState.failed &&
        task.state != DownloadState.cancelled) {
      throw StateError('Only failed or cancelled downloads can be retried.');
    }
    task.state = DownloadState.queued;
    task.error = null;
    task.progress = null;
    task._finished = Completer<void>();
    _publish();
    _start();
  }

  void _start() {
    if (_running) return;
    _running = true;
    _worker = _drain();
  }

  Future<void> _drain() async {
    try {
      while (!_disposed) {
        final pending =
            _tasks.where((task) => task.state == DownloadState.queued);
        if (pending.isEmpty) break;
        final task = pending.first;
        task.state = DownloadState.downloading;
        task.cancelToken = CancelToken();
        _publish();
        try {
          await service.download(
            task.uri,
            task.destination,
            cancelToken: task.cancelToken,
            onProgress: (progress) {
              task.progress = progress;
              _publish();
            },
          );
          task.state = DownloadState.completed;
        } on DioException catch (error) {
          task.state = CancelToken.isCancel(error)
              ? DownloadState.cancelled
              : DownloadState.failed;
          task.error = error;
        } catch (error) {
          task.state = DownloadState.failed;
          task.error = error;
        }
        task._finished.complete();
        _publish();
      }
    } finally {
      _running = false;
    }
  }

  void _publish() {
    if (!_disposed) _changes.add(tasks);
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final task in _tasks) {
      cancel(task.id);
    }
    await _worker;
    await _changes.close();
  }
}
