import 'package:flutter_test/flutter_test.dart';
import 'package:psn_reborn/services/update_service.dart';

void main() {
  test('compares semantic versions without treating 10 as 1', () {
    expect(UpdateService.isNewer('1.10.0', '1.9.0'), isTrue);
    expect(UpdateService.isNewer('1.2.0', '1.2.0'), isFalse);
    expect(UpdateService.isNewer('1.1.0', '1.2.0'), isFalse);
  });
}
