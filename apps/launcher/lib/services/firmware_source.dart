import 'package:dio/dio.dart';

class FirmwareSource {
  FirmwareSource({Dio? client}) : client = client ?? Dio();

  static final supportPage = Uri.parse(
    'https://www.playstation.com/en-us/support/hardware/ps3/system-software/',
  );
  final Dio client;

  Future<Uri> resolve({CancelToken? cancelToken}) async {
    final response = await client.get<String>(
      supportPage.toString(),
      cancelToken: cancelToken,
      options:
          Options(responseType: ResponseType.plain, followRedirects: false),
    );
    return parseDownloadLink(response.data ?? '');
  }

  static Uri parseDownloadLink(String html) {
    final links = RegExp(
      r'''href\s*=\s*["'](https?://[^"'<>\s]+/PS3UPDAT\.PUP)["']''',
      caseSensitive: false,
    ).allMatches(html);
    final candidates = <Uri>{};
    for (final match in links) {
      final uri = Uri.parse(match.group(1)!);
      if (uri.userInfo.isNotEmpty || uri.hasPort || uri.hasQuery) continue;
      if (!RegExp(r'^dus\d{2}\.ps3\.update\.playstation\.net$')
          .hasMatch(uri.host)) {
        continue;
      }
      if (!uri.path.startsWith('/update/ps3/image/')) continue;
      candidates.add(uri);
    }
    if (candidates.length != 1) {
      throw const FormatException(
        'Sony support page has no unambiguous official PS3 firmware link.',
      );
    }
    return candidates.single;
  }

  static bool isOfficialFirmwareUri(Uri uri) =>
      uri.scheme == 'http' &&
      RegExp(r'^dus\d{2}\.ps3\.update\.playstation\.net$')
          .hasMatch(uri.host) &&
      uri.path.startsWith('/update/ps3/image/') &&
      uri.path.endsWith('/PS3UPDAT.PUP') &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      !uri.hasQuery;
}
