import 'dart:convert';
import 'dart:io';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/data/product_mapper.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/pricing/cut_length_pricing.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/memory_storefront_persistence.dart';

class _MockStorageService extends Mock implements StorageService {}

/// Wave 1 shared pricing contract (AUD-001/AUD-002/P1-12): every row of
/// `test/fixtures/wave1_pricing_fixture.json` must reproduce through the
/// single client resolver. The same table is mirrored in the header of
/// `supabase/migrations/098_wave1_money_correctness.sql` for the server
/// core — one contract, two implementations, same expected minor units.
void main() {
  final fixture = jsonDecode(
          File('test/fixtures/wave1_pricing_fixture.json').readAsStringSync())
      as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  group('wave1 pricing fixture', () {
    for (final c in cases) {
      test(c['name'] as String, () {
        final resolved = resolveBaseMinor(
          wholesaleMinor: c['wholesale_list_minor'] as int?,
          overrideMinor: c['override_minor'] as int?,
          baseMinor: c['base_minor'] as int,
        );
        expect(resolved, c['resolved_base_minor'], reason: 'resolved base');

        final flash = c['flash_pct'] as int;
        final qty = c['quantity'] as int;
        if (c['kind'] == 'fixed') {
          final unit = fixedDiscountedUnitMinor(resolved, flash);
          expect(unit, c['discounted_unit_minor'], reason: 'discounted unit');
          expect(unit * qty, c['line_total_minor'], reason: 'line total');
        } else {
          final tier = c['tier_pct'] as int;
          final tenths = c['snapped_tenths'] as int;
          final displayed =
              meteredDisplayedPerMeterMinor(resolved, flash, tier);
          expect(displayed, c['displayed_per_meter_minor'],
              reason: 'displayed per-meter (truncated, display only)');
          final line = meteredCombinedLineMinor(
            baseMinor: resolved,
            flashPct: flash,
            tierPct: tier,
            snappedTenths: tenths,
            quantity: qty,
          );
          expect(line, c['line_total_minor'],
              reason: 'combined line total (half-up once, authoritative)');
        }

        if (c['expected_total_minor'] != null) {
          final total = (c['line_total_minor'] as int) +
              (c['shipping_minor'] as int? ?? 0) -
              (c['coupon_minor'] as int? ?? 0);
          expect(total < 0 ? 0 : total, c['expected_total_minor'],
              reason: 'coupon applies after subtotal(+shipping), floored at 0');
        }
      });
    }
  });

  group(
      'deterministic flash selection (highest pct, earliest end, smallest id)',
      () {
    List<FlashSale> sales() => [
          FlashSale(
              productId: 'p1',
              discountPct: 10,
              endsAt: DateTime.utc(2026, 12, 20),
              id: 'b-id'),
          FlashSale(
              productId: 'p1',
              discountPct: 20,
              endsAt: DateTime.utc(2026, 12, 25),
              id: 'a-id'),
          FlashSale(
              productId: 'p1',
              discountPct: 20,
              endsAt: DateTime.utc(2026, 12, 18),
              id: 'z-id'),
          FlashSale(
              productId: 'p1',
              discountPct: 20,
              endsAt: DateTime.utc(2026, 12, 18),
              id: 'a2-id'),
          const FlashSale(productId: 'p2', discountPct: 50),
        ];

    test('picks 20% earliest-end smallest-id row for the product', () {
      expect(selectFlashDiscountPct(sales(), 'p1'), 20);
      final winner = selectFlashSale(sales(), 'p1');
      expect(winner?.id, 'a2-id');
    });

    test('returns 0 when no active sale matches', () {
      expect(selectFlashDiscountPct(sales(), 'missing'), 0);
      expect(selectFlashSale(const [], 'p1'), isNull);
    });
  });

  group('variant override resolution on Product (AUD-001)', () {
    Product withOverrides() => const Product(
          id: 'p1',
          name: 'Silk',
          category: 'Silk',
          price: Money(10000),
          imageColor: 0xFF064E3B,
          sellByLength: true,
          sizes: ['1m', '2m'],
          colors: ['Emerald'],
          variantPrices: {
            'Emerald-1m': Money(11000),
            'Emerald-2m': Money(8500),
          },
        );

    test('fixed variant resolves its exact override', () {
      expect(withOverrides().effectivePriceFor('Emerald', '2m'),
          const Money(8500));
      expect(withOverrides().effectivePriceFor('Emerald', '5m'),
          const Money(10000));
    });

    test('metered base resolves the 1m override of the chosen color', () {
      expect(
          withOverrides().meteredBasePriceFor('Emerald'), const Money(11000));
      expect(withOverrides().meteredBasePriceFor('Ivory'), const Money(10000));
    });

    test('wholesale list price beats every override', () {
      final p = withOverrides().withWholesalePrice(const Money(7000));
      expect(p.effectivePriceFor('Emerald', '2m'), const Money(7000));
      expect(p.meteredBasePriceFor('Emerald'), const Money(7000));
      expect(p.variantPrices['Emerald-2m'], const Money(8500));
    });

    test('cart line estimates use override + flash (fixed and metered)', () {
      const fixed = CartItem(
        product: Product(
          id: 'p1',
          name: 'Silk',
          category: 'Silk',
          price: Money(10000),
          imageColor: 0xFF064E3B,
          variantPrices: {'Emerald-2m': Money(9999)},
        ),
        color: 'Emerald',
        length: '2m',
        quantity: 2,
      );
      // 9999 * 90 / 100 trunc = 8999 per unit, x2.
      expect(fixed.effectiveLineTotalWithTiers(kWholesaleTiers, flashPct: 10),
          const Money(17998));

      final metered = CartItem(
        product: withOverrides(),
        color: 'Emerald',
        length: '12.5',
      );
      // Base = 1m override 11000; 5% tier -> per-meter 10450; x12.5 = 130625.
      expect(metered.resolvedBasePrice, const Money(11000));
      expect(metered.effectiveLineTotal, const Money(130625));
    });

    // Corrections (honest card price): variant-less surfaces claim the
    // DEFAULT variant's price — the variant details opens with — never
    // the cheapest override (which advertises an uncharged price, or
    // hides a cheaper base variant behind a dearer override).
    test('cardPrice claims the default variant price, honestly', () {
      Product cardProduct({
        Map<String, Money> variantPrices = const {},
        bool sellByLength = false,
      }) =>
          Product(
            id: 'p1',
            name: 'Silk',
            category: 'Silk',
            price: const Money(10000),
            imageColor: 0xFF064E3B,
            sellByLength: sellByLength,
            colors: const ['Emerald', 'Gold'],
            sizes: const ['1m', '2m'],
            variantPrices: variantPrices,
          );

      // No overrides anywhere: the catalog price.
      expect(cardProduct().cardPrice, const Money(10000));

      // EVERY variant overridden: the default (Emerald-1m) price — not
      // the cheapest override (Gold-2m 6000), which details never opens on.
      expect(
        cardProduct(variantPrices: const {
          'Emerald-1m': Money(9000),
          'Emerald-2m': Money(8000),
          'Gold-1m': Money(7000),
          'Gold-2m': Money(6000),
        }).cardPrice,
        const Money(9000),
      );

      // One CHEAP override on a non-default variant: the card must not
      // advertise 5000 — the opened variant charges the catalog price.
      expect(
        cardProduct(variantPrices: const {'Gold-2m': Money(5000)}).cardPrice,
        const Money(10000),
      );

      // One DEAR override on a non-default variant: the cheaper
      // base-price default is not hidden behind it.
      expect(
        cardProduct(variantPrices: const {'Gold-1m': Money(15000)}).cardPrice,
        const Money(10000),
      );

      // A dear override ON the default variant IS the charged price.
      expect(
        cardProduct(variantPrices: const {'Emerald-1m': Money(15000)})
            .cardPrice,
        const Money(15000),
      );

      // Wholesale list still wins over every variant price.
      expect(
        cardProduct(variantPrices: const {'Emerald-1m': Money(9000)})
            .withWholesalePrice(const Money(7000))
            .cardPrice,
        const Money(7000),
      );

      // Metered: per-meter base of the DEFAULT color (its 1m override),
      // not the cheapest meter override of any color.
      expect(
        cardProduct(sellByLength: true, variantPrices: const {
          'Emerald-1m': Money(11000),
          'Gold-1m': Money(9000),
        }).cardPrice,
        const Money(11000),
      );

      // Flash agreement: the flash card discounts the SAME default
      // price the card claims, so banner and checkout cannot drift.
      final flashed =
          cardProduct(variantPrices: const {'Emerald-1m': Money(9000)});
      expect(
        fixedDiscountedUnitMinor(flashed.cardPrice.minorUnits, 20),
        fixedDiscountedUnitMinor(
            flashed.effectivePriceFor('Emerald', '1m').minorUnits, 20),
      );
      expect(fixedDiscountedUnitMinor(flashed.cardPrice.minorUnits, 20), 7200);
    });

    test('mapper carries price_override onto the entity (AUD-001)', () {
      final product = ProductCodec.fromRow(
        {
          'id': 'p1',
          'name': 'Silk',
          'base_price': 10000,
          'categories': {'name': 'Silk'},
        },
        [
          {
            'size': '1m',
            'color': 'Emerald',
            'stock': 9,
            'price_override': null,
          },
          {
            'size': '2m',
            'color': 'Emerald',
            'stock': 5,
            'price_override': 8500,
          },
        ],
        storageService: _MockStorageService(),
      );
      expect(product, isNotNull);
      expect(product!.variantPrices, {'Emerald-2m': const Money(8500)});
      expect(product.effectivePriceFor('Emerald', '2m'), const Money(8500));
      // No 1m override row → metered base falls back to the catalog price.
      expect(product.meteredBasePriceFor('Emerald'), const Money(10000));

      final roundTripped = ProductCodec.decode(
          ProductCodec.encode(product).cast<Object?, Object?>());
      expect(roundTripped?.variantPrices, {'Emerald-2m': const Money(8500)});
    });

    test('cart cubit resolves live flash discounts on every emit', () async {
      const plain = Product(
        id: 'p1',
        name: 'Silk',
        category: 'Silk',
        price: Money(10000),
        imageColor: 0xFF064E3B,
        colors: ['Emerald'],
        sizes: ['2m'],
      );
      var sales = [
        const FlashSale(productId: 'p1', discountPct: 20),
      ];
      final cubit = CartCubit(
        MemoryStorefrontPersistence(),
        flashSalesProvider: () => sales,
      );
      addTearDown(cubit.close);

      cubit.add(plain);
      expect(cubit.state.flashDiscounts, {'p1': 20});
      // Fixed line at the catalog base: flash 20% -> unit 8000.
      expect(cubit.state.subtotal, const Money(8000));

      // A duplicate row for p1 plus a sale for p2: the provider
      // re-resolves (dedupe by product) on the next emit.
      sales = [
        const FlashSale(productId: 'p1', discountPct: 20),
        const FlashSale(productId: 'p1', discountPct: 20),
        const FlashSale(productId: 'p2', discountPct: 10),
      ];
      cubit.add(plain);
      expect(cubit.state.flashDiscounts, {'p1': 20, 'p2': 10});

      // Same key count, different percent: the equality walk must
      // reject the stale map and re-resolve.
      sales = [
        const FlashSale(productId: 'p1', discountPct: 25),
        const FlashSale(productId: 'p3', discountPct: 10),
      ];
      cubit.add(plain);
      expect(cubit.state.flashDiscounts, {'p1': 25, 'p3': 10});
    });

    test('sample lines never take flash (fixed sample price server-side)', () {
      final sample = CartItem(
        product: withOverrides(),
        color: 'Emerald',
        length: 'sample',
        sample: true,
      );
      expect(sample.effectiveLineTotalWithTiers(kWholesaleTiers, flashPct: 50),
          Money.zero);
    });
  });
}
