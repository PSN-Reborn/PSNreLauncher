import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/download_service.dart';

void main() {
  test('firmware source is official HTTPS Sony host', () {
    final uri = DownloadService.officialFirmwareUri;
    expect(uri.scheme, 'https');
    expect(uri.host, 'dus01.ps3.update.playstation.net');
    expect(uri.path.endsWith('/PS3UPDAT.PUP'), isTrue);
  });
}
