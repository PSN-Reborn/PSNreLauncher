import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

class DownloadProgress {
  const DownloadProgress({required this.received, required this.total, required this.speed});
  final int received;
  final int total;
  final int speed;
  double? get fraction => total > 0 ? received / total : null;
}

class DownloadService {
  DownloadService({Dio? client}) : client = client ?? Dio();
  final Dio client;

  Future<File> download(Uri uri, File destination, {void Function(DownloadProgress progress)? onProgress, CancelToken? cancelToken}) async {
    final temporary = File('${destination.path}.part');
    await temporary.parent.create(recursive: true);
    var lastReceived = 0;
    var lastTick = DateTime.now();
    await client.download(uri.toString(), temporary.path, cancelToken: cancelToken, deleteOnError: false, onReceiveProgress: (received, total) {
      final now = DateTime.now();
      final elapsed = now.difference(lastTick).inMilliseconds;
      final speed = elapsed > 0 ? ((received - lastReceived) * 1000 ~/ elapsed) : 0;
      lastReceived = received;
      lastTick = now;
      onProgress?.call(DownloadProgress(received: received, total: total, speed: speed));
    });
    await temporary.rename(destination.path);
    return destination;
  }
}
