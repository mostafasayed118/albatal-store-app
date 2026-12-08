import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/low_stock_variant.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_low_stock_cubit.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_status.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  late _MockAdminRepository repo;

  setUp(() {
    repo = _MockAdminRepository();
  });

  AdminLowStockCubit build() => AdminLowStockCubit(sales: repo, catalog: repo);

  group('AdminLowStockCubit', () {
    blocTest<AdminLowStockCubit, AdminLowStockState>(
      'loadLowStockProducts emits typed variants on Success',
      setUp: () {
        when(() => repo.getLowStockProducts(threshold: 5))
            .thenAnswer((_) async => const Success([
                  LowStockVariant(
                    variantId: 'v1',
                    productName: 'Silk',
                    size: '1m',
                    color: 'Emerald',
                    stock: 2,
                  ),
                ]));
      },
      build: build,
      act: (cubit) => cubit.loadLowStockProducts(),
      expect: () => [
        isA<AdminLowStockState>()
            .having((s) => s.status, 'status', AdminStatus.ready)
            .having((s) => s.products.length, 'lowStock.length', 1)
            .having((s) => s.products[0].variantId, 'variantId', 'v1'),
      ],
    );

    blocTest<AdminLowStockCubit, AdminLowStockState>(
      'loadLowStockProducts emits error with the failure code on Failure',
      setUp: () {
        when(() => repo.getLowStockProducts(threshold: 5)).thenAnswer(
            (_) async => const Failure(
                AppError('low stock failed', code: 'admin_low_stock_failed')));
      },
      build: build,
      act: (cubit) => cubit.loadLowStockProducts(),
      expect: () => [
        isA<AdminLowStockState>()
            .having((s) => s.status, 'status', AdminStatus.error)
            .having((s) => s.errorMessage, 'errorMessage', 'low stock failed')
            .having((s) => s.errorCode, 'errorCode', 'admin_low_stock_failed'),
      ],
    );

    blocTest<AdminLowStockCubit, AdminLowStockState>(
      'updateStock reloads low stock on Success',
      setUp: () {
        when(() => repo.updateStock('v1', 9))
            .thenAnswer((_) async => const Success(null));
        when(() => repo.getLowStockProducts(threshold: 5))
            .thenAnswer((_) async => const Success([]));
      },
      build: build,
      act: (cubit) => cubit.updateStock('v1', 9),
      verify: (_) {
        verify(() => repo.updateStock('v1', 9)).called(1);
        verify(() => repo.getLowStockProducts(threshold: 5)).called(1);
      },
    );

    blocTest<AdminLowStockCubit, AdminLowStockState>(
      'updateStock emits error on Failure',
      setUp: () {
        when(() => repo.updateStock('v1', 9)).thenAnswer(
            (_) async => const Failure(AppError('Failed to update stock')));
      },
      build: build,
      act: (cubit) => cubit.updateStock('v1', 9),
      expect: () => [
        isA<AdminLowStockState>()
            .having((s) => s.status, 'status', AdminStatus.error)
            .having((s) => s.errorMessage, 'errorMessage',
                'Failed to update stock'),
      ],
    );

    test('clearError returns to ready without dropping the rows', () async {
      when(() => repo.getLowStockProducts(threshold: 5))
          .thenAnswer((_) async => const Success([
                LowStockVariant(
                  variantId: 'v1',
                  productName: 'Silk',
                  size: '1m',
                  color: 'Emerald',
                  stock: 2,
                ),
              ]));
      when(() => repo.updateStock('v1', -1))
          .thenAnswer((_) async => const Failure(AppError('bad stock')));
      final cubit = build();
      addTearDown(cubit.close);

      await cubit.loadLowStockProducts();
      await cubit.updateStock('v1', -1);
      expect(cubit.state.status, AdminStatus.error);

      cubit.clearError();
      expect(cubit.state.status, AdminStatus.ready);
      expect(cubit.state.products, hasLength(1));
    });
  });
}
