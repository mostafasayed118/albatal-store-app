import 'package:al_batal_elite/shared/services/product_share_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('productUrl (§5)', () {
    test('builds canonical product links from the env base url', () {
      // P1-17: WEB_BASE_URL has no production default, and this test
      // run passes no define, so the base is empty and the link is
      // origin-relative. Production builds must pass the real
      // deployed origin via --dart-define (validate() fails without it).
      expect(productUrl('fabric-42'), '/product/fabric-42');
    });
  });
}
