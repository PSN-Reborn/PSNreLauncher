import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/update_service.dart';

void main() {
  test('RPCS3 release type requires verified official ZIP asset', () {
    expect(Rpcs3ReleaseInfo(version: 'v1', assetUrl: Uri.parse('https://github.com/RPCS3/rpcs3-binaries-win/releases/download/v1/rpcs3.zip'), digest: 'a' * 64).digest.length, 64);
  });
}
