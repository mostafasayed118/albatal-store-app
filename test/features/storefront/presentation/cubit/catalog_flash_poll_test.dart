import 'dart:async';

import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/flash_sale.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/catalog_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/catalog_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/flash_sale_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockCatalog extends Mock implements CatalogRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(<String>[]);
  });

  test('concurrent flash loads share a single request', () async {
    final repo = _MockCatalog();
    final completer = Completer<Result<List<FlashSale>>>();
    var calls = 0;
    when(() => repo.getActiveFlashSales()).thenAnswer((_) {
      calls++;
      return completer.future;
    });

    final cubit = FlashSaleCubit(repo);
    final first = cubit.loadFlashSales();
    final second = cubit.loadFlashSales();

    expect(calls, 1, reason: 'the second caller must join the first fetch');
    completer.complete(const Success(<FlashSale>[]));
    await Future.wait([first, second]);

    expect(calls, 1);
    await cubit.close();
  });

  test('a changed sales list is emitted on refresh', () async {
    final repo = _MockCatalog();
    var calls = 0;
    when(() => repo.getActiveFlashSales()).thenAnswer((_) async {
      calls++;
      return Success([
        FlashSale(
          productId: 'p$calls',
          discountPct: calls == 1 ? 10 : 20,
        )
      ]);
    });
    final cubit = FlashSaleCubit(repo);

    await cubit.loadFlashSales();
    expect(cubit.state.flashSales.single.discountPct, 10);

    await cubit.loadFlashSales();
    expect(cubit.state.flashSales.single.discountPct, 20);
    await cubit.close();
  });

  test('a filter reload does not re-fetch flash sales', () async {
    final repo = _MockCatalog();
    var flashCalls = 0;
    when(() => repo.fetchProducts())
        .thenAnswer((_) async => const Success(<Product>[]));
    when(() => repo.fetchCategories())
        .thenAnswer((_) async => const Success(<String>['All']));
    when(() => repo.getActiveFlashSales()).thenAnswer((_) async {
      flashCalls++;
      return const Success(<FlashSale>[]);
    });

    final cubit = CatalogCubit(repo);
    await cubit.load();
    await cubit.loadFirstPage();
    await cubit.loadFirstPage();

    expect(flashCalls, 1);
    await cubit.close();
  });
}
