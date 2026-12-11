import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

class DownloadProgress {
  const DownloadProgress(
      {required this.received, required this.total, required this.speed});
  final int received;
  final int total;
  final int speed;
  double? get fraction => total > 0 ? received / total : null;
}

class DownloadService {
  DownloadService({Dio? client}) : client = client ?? Dio();
  final Dio client;
  static const officialFirmwareUri = Uri.parse(
      'https://dus01.ps3.update.playstation.net/update/ps3/image/us/2026_0318_a2b60b6ac1d2e49e230144345616927c/PS3UPDAT.PUP');

  Future<File> download(Uri uri, File destination,
      {void Function(DownloadProgress progress)? onProgress,
      CancelToken? cancelToken}) async {
    final temporary = File('${destination.path}.part');
    await temporary.parent.create(recursive: true);
    var lastReceived = 0;
    var lastTick = DateTime.now();
    await client.download(uri.toString(), temporary.path,
        cancelToken: cancelToken,
        deleteOnError: false, onReceiveProgress: (received, total) {
      final now = DateTime.now();
      final elapsed = now.difference(lastTick).inMilliseconds;
      final speed =
          elapsed > 0 ? ((received - lastReceived) * 1000 ~/ elapsed) : 0;
      lastReceived = received;
      lastTick = now;
      onProgress?.call(
          DownloadProgress(received: received, total: total, speed: speed));
    });
    await temporary.rename(destination.path);
    return destination;
  }

  Future<File> downloadFirmware(File destination,
      {void Function(DownloadProgress progress)? onProgress,
      CancelToken? cancelToken}) {
    return download(officialFirmwareUri, destination,
        onProgress: onProgress, cancelToken: cancelToken);
  }
}
