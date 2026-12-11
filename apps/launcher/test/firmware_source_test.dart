import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/firmware_source.dart';

void main() {
  const link = 'http://dus01.ps3.update.playstation.net/'
      'update/ps3/image/us/version/PS3UPDAT.PUP';

  test('discovers official link without pinning an obsolete version', () {
    final uri =
        FirmwareSource.parseDownloadLink('<a href="$link">Download</a>');
    expect(uri.scheme, 'http');
    expect(uri.host, 'dus01.ps3.update.playstation.net');
    expect(uri.path, endsWith('/version/PS3UPDAT.PUP'));
  });

  test('duplicate official links are accepted', () {
    expect(
      FirmwareSource.parseDownloadLink('<a href="$link"><a href="$link">'),
      Uri.parse(link),
    );
  });

  test('HTTP exception rejects other hosts, paths and credentials', () {
    expect(FirmwareSource.isOfficialFirmwareUri(Uri.parse(link)), isTrue);
    for (final value in [
      link.replaceFirst('dus01', 'evil'),
      link.replaceFirst('/update/ps3/image/', '/other/'),
      link.replaceFirst('http://', 'http://user@'),
      '$link?redirect=other',
      link.replaceFirst('.net/', '.net.evil.invalid/'),
    ]) {
      expect(FirmwareSource.isOfficialFirmwareUri(Uri.parse(value)), isFalse);
    }
  });

  test('rejects mirrors, userinfo, lookalike hosts and ambiguous links', () {
    for (final url in [
      link.replaceFirst('dus01.ps3.update.playstation.net', 'mirror.invalid'),
      link.replaceFirst('http://', 'http://user@'),
      '$link?redirect=other',
      link.replaceFirst('.net/', '.net.evil.invalid/'),
    ]) {
      expect(
        () => FirmwareSource.parseDownloadLink('<a href="$url">'),
        throwsFormatException,
      );
    }
    expect(
      () => FirmwareSource.parseDownloadLink(
        '<a href="$link"><a href="${link.replaceFirst('/version/', '/other/')}">',
      ),
      throwsFormatException,
    );
  });
}
