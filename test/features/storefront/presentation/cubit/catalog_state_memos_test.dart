import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/catalog_filters.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_state.dart';
import 'package:flutter_test/flutter_test.dart';

const _silk = Product(
  id: 'silk-01',
  name: 'Royal Emerald Silk',
  category: 'Silk',
  price: Money.egp(1290),
  imageColor: 0xFF176B57,
);

const _cotton = Product(
  id: 'cotton-01',
  name: 'Egyptian Cotton',
  category: 'Cotton',
  price: Money.egp(690),
  imageColor: 0xFFE9D9B5,
);

void main() {
  group('CatalogState memo adoption contract (P2-37)', () {
    test('copyWith over unchanged products+filters reuses memoized views', () {
      final state = CatalogState(allProducts: const [_silk, _cotton]);
      final visibleBefore = state.visible;
      final colorsBefore = state.availableColors;

      final next = state.copyWith(status: CatalogStatus.ready);

      // Same derived-view instances: no O(n log n) recompute on
      // data-only emits.
      expect(identical(next.visible, visibleBefore), isTrue);
      expect(identical(next.availableColors, colorsBefore), isTrue);
      expect(next.visible, hasLength(2));
    });

    test('copyWith over a new product list recomputes derived views', () {
      final state = CatalogState(allProducts: const [_silk, _cotton]);
      final visibleBefore = state.visible;

      final next = state.copyWith(allProducts: const [_silk]);

      expect(identical(next.visible, visibleBefore), isFalse);
      expect(next.visible, hasLength(1));
      // The original state keeps its own views untouched.
      expect(state.visible, hasLength(2));
    });

    test('copyWith over new filters recomputes the visible view', () {
      final state = CatalogState(allProducts: const [_silk, _cotton]);
      final visibleBefore = state.visible;

      final next =
          state.copyWith(filters: const CatalogFilters(category: 'Silk'));

      expect(next.visible, [_silk]);
      expect(identical(next.visible, visibleBefore), isFalse);
    });

    test('a directly constructed state memoizes per instance', () {
      final a = CatalogState(allProducts: const [_silk]);
      final b = CatalogState(allProducts: const [_silk]);

      expect(identical(a.visible, a.visible), isTrue);
      expect(identical(a.visible, b.visible), isFalse);
    });
  });
}
