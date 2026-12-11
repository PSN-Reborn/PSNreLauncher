import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/update_service.dart';

void main() {
  const name = 'rpcs3-v0.0.44-20769-33afa21f_win64_msvc.7z';
  const url =
      'https://github.com/RPCS3/rpcs3-binaries-win/releases/download/build-123/$name';
  late Map<String, dynamic> asset;
  late UpdateService service;
  setUp(() {
    asset = {
      'name': name,
      'browser_download_url': url,
      'digest': 'sha256:${'a' * 64}'
    };
    final client = Dio();
    client.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      handler.resolve(Response<String>(
          requestOptions: options,
          statusCode: 200,
          data: jsonEncode({
            'tag_name': 'build-123',
            'assets': [asset]
          })));
    }));
    service = UpdateService(client: client);
    addTearDown(client.close);
  });
  test('selects official Windows 7z archive and its digest', () async {
    final release = await service.latestRpcs3Release();
    expect(release!.assetUrl.toString(), url);
    expect(release.digest, 'a' * 64);
    expect(
        await service.latestRpcs3Release(currentVersion: 'build-123'), isNull);
  });
  test('rejects missing digest', () async {
    asset.remove('digest');
    await expectLater(service.latestRpcs3Release(), throwsFormatException);
  });
  test('rejects another GitHub repository', () async {
    asset['browser_download_url'] = url.replaceFirst('/RPCS3/', '/untrusted/');
    await expectLater(service.latestRpcs3Release(), throwsFormatException);
  });
  test('does not select checksum sidecar instead of archive', () async {
    asset['name'] = '$name.sha256';
    await expectLater(service.latestRpcs3Release(), throwsFormatException);
  });
}
