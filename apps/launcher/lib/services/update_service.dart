import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

class ReleaseInfo {
  const ReleaseInfo(
      {required this.version,
      required this.notes,
      required this.assetUrl,
      required this.digest});
  final String version;
  final String notes;
  final Uri assetUrl;
  final String digest;
}

class Rpcs3ReleaseInfo {
  const Rpcs3ReleaseInfo(
      {required this.version, required this.assetUrl, required this.digest});
  final String version;
  final Uri assetUrl;
  final String digest;
}

class UpdateService {
  UpdateService({Dio? client}) : client = client ?? Dio();
  final Dio client;

  Future<Rpcs3ReleaseInfo?> latestRpcs3Release({String? currentVersion}) async {
    final response = await client.get<String>(
      'https://api.github.com/repos/RPCS3/rpcs3-binaries-win/releases/latest',
      options: Options(
          responseType: ResponseType.plain,
          headers: {'Accept': 'application/vnd.github+json'}),
    );
    final data = jsonDecode(response.data!) as Map<String, dynamic>;
    final version = data['tag_name'] as String?;
    if (version == null ||
        (currentVersion != null && version == currentVersion)) return null;
    final assets = (data['assets'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final asset = assets.cast<Map<String, dynamic>?>().firstWhere(
          (item) =>
              item?['name'] is String &&
              RegExp(r'_win64_[^/]+\.(7z|zip)$')
                  .hasMatch(item!['name'] as String),
          orElse: () => null,
        );
    final url = asset?['browser_download_url'] as String?;
    final digest = asset?['digest'] as String?;
    if (url == null ||
        digest == null ||
        !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest)) {
      throw const FormatException(
          'RPCS3 release lacks a verifiable Windows x64 archive.');
    }
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        !uri.path.startsWith(
            '/RPCS3/rpcs3-binaries-win/releases/download/$version/')) {
      throw const FormatException('Unexpected RPCS3 asset URL.');
    }
    return Rpcs3ReleaseInfo(
        version: version,
        assetUrl: uri,
        digest: digest.substring(7).toLowerCase());
  }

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
    final digest = asset?['digest'] as String?;
    if (digest == null ||
        !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest)) {
      throw const FormatException(
          'Release lacks a valid GitHub SHA-256 digest.');
    }
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        !uri.path.startsWith('/PSN-Reborn/PSNreLauncher/releases/download/')) {
      throw const FormatException('Unexpected release asset URL.');
    }
    return ReleaseInfo(
        version: version,
        notes: data['body'] as String? ?? '',
        assetUrl: uri,
        digest: digest.substring(7).toLowerCase());
  }

  static Future<void> verifyInstaller(File installer, String expected) async {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) {
      throw const FormatException('Invalid expected SHA-256 digest.');
    }
    final actual = await sha256.bind(installer.openRead()).first;
    if (actual.toString() != expected) {
      throw const FormatException(
          'Update checksum mismatch. Installer was not executed.');
    }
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
