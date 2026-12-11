import 'dart:io';

import 'package:dio/dio.dart';

import 'firmware_source.dart';

class DownloadProgress {
  const DownloadProgress({
    required this.received,
    required this.total,
    required this.speed,
  });

  final int received;
  final int total;
  final int speed;
  double? get fraction => total > 0 ? received / total : null;
  Duration? get remaining => total > 0 && speed > 0
      ? Duration(seconds: (total - received) ~/ speed)
      : null;
}

class DownloadService {
  DownloadService({Dio? client}) : client = client ?? Dio();

  final Dio client;

  Future<File> download(
    Uri uri,
    File destination, {
    void Function(DownloadProgress progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final officialFirmware = FirmwareSource.isOfficialFirmwareUri(uri);
    if (uri.scheme != 'https' && !officialFirmware) {
      throw ArgumentError.value(
          uri, 'uri', 'HTTPS required except official Sony firmware endpoint');
    }
    if (await destination.exists()) {
      throw FileSystemException('Destination already exists', destination.path);
    }
    final temporary = File('${destination.path}.part');
    await temporary.parent.create(recursive: true);
    final elapsed = Stopwatch()..start();
    var lastReceived = 0;
    var totalBytes = -1;
    await client.download(
      uri.toString(),
      temporary.path,
      options: Options(followRedirects: !officialFirmware),
      cancelToken: cancelToken,
      deleteOnError: false,
      onReceiveProgress: (received, total) {
        lastReceived = received;
        totalBytes = total;
        final milliseconds = elapsed.elapsedMilliseconds;
        onProgress?.call(DownloadProgress(
          received: received,
          total: total,
          speed: milliseconds == 0 ? 0 : received * 1000 ~/ milliseconds,
        ));
      },
    );
    if (cancelToken?.isCancelled ?? false) {
      throw DioException(
        requestOptions: RequestOptions(path: uri.toString()),
        type: DioExceptionType.cancel,
      );
    }
    if (totalBytes >= 0 && lastReceived != totalBytes) {
      throw const FormatException('Incomplete download');
    }
    await temporary.rename(destination.path);
    return destination;
  }
}
