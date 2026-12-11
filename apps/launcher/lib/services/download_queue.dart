import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  DownloadQueue({DownloadService? service, this.preferences})
      : service = service ?? DownloadService() {
    try {
      final stored = preferences?.getString('download_history');
      if (stored == null) return;
      final records = jsonDecode(stored) as List<dynamic>;
      final restored = <DownloadTask>[];
      for (final record in records) {
        final data = record as Map<String, dynamic>;
        final task = DownloadTask(
          id: restored.length,
          uri: Uri.parse(data['uri'] as String),
          destination: File(data['destination'] as String),
        );
        task.state = DownloadState.values.byName(data['state'] as String);
        task.error = data['error'] as String?;
        if (task.state == DownloadState.queued ||
            task.state == DownloadState.downloading) {
          task.state = DownloadState.cancelled;
          task.error =
              'Interrupted by launcher shutdown. Retry to restart download.';
        }
        task._finished.complete();
        restored.add(task);
      }
      _tasks.addAll(restored);
    } catch (error) {
      historyError = 'Could not restore download history: $error';
    }
  }

  final DownloadService service;
  final SharedPreferences? preferences;
  String? historyError;
  Future<void> _writes = Future<void>.value();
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
              _publish(persist: false);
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

  void _publish({bool persist = true}) {
    if (persist && preferences != null && historyError == null) {
      final snapshot = jsonEncode(_tasks
          .map((task) => {
                'uri': task.uri.toString(),
                'destination': task.destination.path,
                'state': task.state.name,
                'error': task.error?.toString(),
              })
          .toList());
      _writes = _writes.then((_) async {
        try {
          if (!await preferences!.setString('download_history', snapshot)) {
            throw StateError('Storage rejected download history.');
          }
        } catch (error) {
          historyError = 'Could not save download history: $error';
          if (!_disposed) _changes.add(tasks);
        }
      });
    }
    if (!_disposed) _changes.add(tasks);
  }

  Future<void> flushHistory() => _writes;

  Future<void> dispose() async {
    _disposed = true;
    for (final task in _tasks) {
      cancel(task.id);
    }
    await _worker;
    await _writes;
    await _changes.close();
  }
}
