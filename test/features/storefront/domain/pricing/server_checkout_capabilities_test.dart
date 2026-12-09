import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/domain/pricing/cut_length_pricing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServerCheckoutCapabilities.fromConfigValues (P1-18)', () {
    test('empty config resolves to the compile-time fallback exactly', () {
      final caps = ServerCheckoutCapabilities.fromConfigValues(const {});

      expect(caps.sampleCheckoutEnabled, serverSampleCheckoutEnabled);
      expect(caps.meteredCheckoutEnabled, serverMeteredCheckoutEnabled);
      expect(caps.tiers, kWholesaleTiers);
      expect(caps.discountPercentAt(25), 10);
      expect(caps.discountPercentAt(10), 5);
      expect(caps.discountPercentAt(9.5), 0);
    });

    test('fetched false flags disable each path independently', () {
      final caps = ServerCheckoutCapabilities.fromConfigValues(const {
        ServerCheckoutCapabilities.sampleCheckoutEnabledKey: 'false',
        ServerCheckoutCapabilities.meteredCheckoutEnabledKey: 'true',
      });

      expect(caps.sampleCheckoutEnabled, isFalse);
      expect(caps.meteredCheckoutEnabled, isTrue);
    });

    test('fetched ladder replaces the fallback, sorted descending', () {
      final caps = ServerCheckoutCapabilities.fromConfigValues(const {
        ServerCheckoutCapabilities.wholesaleTiersKey: '20:7,50:15',
      });

      expect(caps.tiers, [
        (minMeters: 50.0, discountPercent: 15),
        (minMeters: 20.0, discountPercent: 7),
      ]);
      expect(caps.discountPercentAt(50), 15);
      expect(caps.discountPercentAt(20), 7);
      expect(caps.discountPercentAt(19.5), 0);
      // The free function accepts the fetched ladder explicitly too.
      expect(tierDiscountPercent(20, tiers: caps.tiers), 7);
      expect(
        tieredPerMeterPrice(const Money(10000), 20, tiers: caps.tiers),
        const Money(9300),
      );
    });

    test('unparseable flag values keep the fallback, not a silent off', () {
      final caps = ServerCheckoutCapabilities.fromConfigValues(const {
        ServerCheckoutCapabilities.sampleCheckoutEnabledKey: 'yes',
        ServerCheckoutCapabilities.meteredCheckoutEnabledKey: ' OFF ',
      });

      expect(caps.sampleCheckoutEnabled, isTrue);
      expect(caps.meteredCheckoutEnabled, isTrue);
    });

    test('malformed tier strings reject the whole ladder to fallback', () {
      for (final bad in ['25-10', '25:110', '0:5', '25:10,abc', '']) {
        final caps = ServerCheckoutCapabilities.fromConfigValues({
          ServerCheckoutCapabilities.wholesaleTiersKey: bad,
        });
        expect(caps.tiers, kWholesaleTiers, reason: 'ladder: "$bad"');
      }
    });

    test('extension helpers price off an explicit fetched ladder', () {
      const caps = ServerCheckoutCapabilities(
        sampleCheckoutEnabled: true,
        meteredCheckoutEnabled: true,
        tiers: [(minMeters: 10.0, discountPercent: 20)],
      );
      final item = CartItem(
        product: _fabric(),
        color: 'Emerald',
        length: '12.5',
      );

      // 20% fetched tier (vs 5% fallback): 12000*80/100 = 9600/m,
      // 9600 * 12.5 = 120000 line total.
      expect(
          item.effectivePerMeterPriceWithTiers(caps.tiers), const Money(9600));
      expect(item.effectiveLineTotalWithTiers(caps.tiers), const Money(120000));
      // Fallback getters are untouched.
      expect(item.effectivePerMeterPrice, const Money(11400));
      expect(item.effectiveLineTotal, const Money(142500));
    });
  });
}

Product _fabric() => const Product(
      id: 'p1',
      name: 'Silk Roll',
      category: 'Silk',
      price: Money(12000),
      imageColor: 0xFF064E3B,
      sellByLength: true,
      minCutMeters: 1.0,
    );
