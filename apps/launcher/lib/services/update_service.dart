import 'dart:convert';

import 'package:dio/dio.dart';

class ReleaseInfo {
  const ReleaseInfo(
      {required this.version, required this.notes, required this.assetUrl});
  final String version;
  final String notes;
  final Uri assetUrl;
}

class UpdateService {
  UpdateService({Dio? client}) : client = client ?? Dio();
  final Dio client;

  Future<ReleaseInfo?> latestLauncherRelease(
      {required String currentVersion}) async {
    final response = await client.get<String>(
      'https://api.github.com/repos/PSN-Reborn/PSNreLauncher/releases/latest',
      options: Options(
          responseType: ResponseType.plain,
          headers: {'Accept': 'application/vnd.github+json'}),
    );
    final data = jsonDecode(response.data!) as Map<String, dynamic>;
    final version = (data['tag_name'] as String?)?.replaceFirst('v', '');
    if (version == null || !isNewer(version, currentVersion)) return null;
    final assets = (data['assets'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final asset = assets.cast<Map<String, dynamic>?>().firstWhere(
        (item) => item?['name'] == 'PSN-Reborn-Setup-x64.exe',
        orElse: () => null);
    final url = asset?['browser_download_url'] as String?;
    if (url == null) return null;
    return ReleaseInfo(
        version: version,
        notes: data['body'] as String? ?? '',
        assetUrl: Uri.parse(url));
  }

  static bool isNewer(String candidate, String current) {
    final next = candidate.split('.').map(int.parse).toList();
    final installed = current.split('.').map(int.parse).toList();
    for (var index = 0; index < 3; index++) {
      final a = index < next.length ? next[index] : 0;
      final b = index < installed.length ? installed[index] : 0;
      if (a != b) return a > b;
    }
    return false;
  }
}
