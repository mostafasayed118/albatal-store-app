import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_variant.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_variants_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  late _MockAdminRepository repository;
  const productId = 'p-1';
  const variant = AdminVariant(
    variantId: 'v-1',
    size: '2m',
    color: 'Emerald',
    stock: 4,
    priceOverride: Money(120000),
  );

  AdminVariantsCubit buildCubit() => AdminVariantsCubit(
        productId: productId,
        repository: repository,
      );

  setUp(() {
    repository = _MockAdminRepository();
    when(() => repository.getVariants(any()))
        .thenAnswer((_) async => const Success(<AdminVariant>[]));
    when(() => repository.adminUpsertVariant(
          productId: any(named: 'productId'),
          size: any(named: 'size'),
          color: any(named: 'color'),
          stock: any(named: 'stock'),
          priceOverride: any(named: 'priceOverride'),
        )).thenAnswer((_) async => const Success('v-1'));
  });

  test('load publishes the variant list', () async {
    when(() => repository.getVariants(productId))
        .thenAnswer((_) async => const Success([variant]));
    final cubit = buildCubit();
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.status, AdminVariantsStatus.ready);
    expect(cubit.state.variants, const [variant]);
    expect(cubit.state.errorCode, isNull);
  });

  test('a failed load exposes the coded error and retry clears it', () async {
    when(() => repository.getVariants(productId)).thenAnswer(
      (_) async => const Failure(AppError('nope', code: 'variants_failed')),
    );
    final cubit = buildCubit();
    addTearDown(cubit.close);

    await cubit.load();
    expect(cubit.state.status, AdminVariantsStatus.error);
    expect(cubit.state.errorCode, 'variants_failed');

    when(() => repository.getVariants(productId))
        .thenAnswer((_) async => const Success([variant]));
    await cubit.load();
    expect(cubit.state.status, AdminVariantsStatus.ready);
    expect(cubit.state.errorCode, isNull);
  });

  test('saveVariant succeeds, reloads and propagates Success', () async {
    when(() => repository.getVariants(productId))
        .thenAnswer((_) async => const Success([variant]));
    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.load();

    final result = await cubit.saveVariant(
      size: '2m',
      color: 'Emerald',
      stock: 4,
      priceOverride: const Money(120000),
    );

    expect(result, isA<Success<String>>());
    expect(cubit.state.variants, const [variant]);
  });

  test('a failed save propagates the coded Failure without wiping the list',
      () async {
    when(() => repository.getVariants(productId))
        .thenAnswer((_) async => const Success([variant]));
    when(() => repository.adminUpsertVariant(
          productId: any(named: 'productId'),
          size: any(named: 'size'),
          color: any(named: 'color'),
          stock: any(named: 'stock'),
          priceOverride: any(named: 'priceOverride'),
        )).thenAnswer(
      (_) async =>
          const Failure(AppError('bounced', code: 'variant_save_failed')),
    );
    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.load();

    final result = await cubit.saveVariant(
      size: '2m',
      color: 'Emerald',
      stock: 4,
    );

    expect(result, isA<Failure<String>>());
    expect((result as Failure).error.code, 'variant_save_failed');
    expect(cubit.state.variants, const [variant]);
  });

  test('an in-flight second save is rejected without a second repository call',
      () async {
    final completer = Completer<Result<String>>();
    when(() => repository.adminUpsertVariant(
          productId: any(named: 'productId'),
          size: any(named: 'size'),
          color: any(named: 'color'),
          stock: any(named: 'stock'),
          priceOverride: any(named: 'priceOverride'),
        )).thenAnswer((_) => completer.future);
    final cubit = buildCubit();
    addTearDown(cubit.close);
    await cubit.load();

    final first = cubit.saveVariant(size: 'a', color: 'b', stock: 1);
    final second = await cubit.saveVariant(size: 'x', color: 'y', stock: 2);
    expect(second, isA<Failure<String>>());
    expect((second as Failure).error.code, 'save_in_flight');

    completer.complete(const Success('v-2'));
    await first;
    verify(() => repository.adminUpsertVariant(
          productId: productId,
          size: 'a',
          color: 'b',
          stock: 1,
          priceOverride: null,
        )).called(1);
  });

  test('state equality and copyWith keep Equatable semantics', () {
    const a = AdminVariantsState();
    expect(a, const AdminVariantsState());
    expect(a.copyWith(status: AdminVariantsStatus.loading), isNot(a));
    expect(
      a.copyWith(status: AdminVariantsStatus.loading).status,
      AdminVariantsStatus.loading,
    );
  });
}
