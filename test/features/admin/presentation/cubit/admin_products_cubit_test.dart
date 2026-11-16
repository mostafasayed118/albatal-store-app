import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_products_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

const _p1 = AdminProduct(
  id: 'p-1',
  name: 'Royal Emerald Silk',
  slug: 'royal-emerald-silk',
  categoryId: 'c-1',
  categoryName: 'Silk',
  basePrice: Money(129000),
  isActive: true,
);

void main() {
  late _MockAdminRepository repository;

  setUp(() {
    repository = _MockAdminRepository();
  });

  test('load emits loading then ready with the product list', () async {
    when(() => repository.getAllProducts())
        .thenAnswer((_) async => const Success([_p1]));
    final cubit = AdminProductsCubit(repository: repository);
    addTearDown(cubit.close);
    final states = <AdminProductsStatus>[];
    final sub = cubit.stream.listen((s) => states.add(s.status));

    await cubit.load();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(states, [AdminProductsStatus.loading, AdminProductsStatus.ready]);
    expect(cubit.state.products, const [_p1]);
    expect(cubit.state.errorCode, isNull);
  });

  test('a failed load exposes the coded error; retry clears it', () async {
    when(() => repository.getAllProducts()).thenAnswer(
      (_) async =>
          const Failure(AppError('diagnosis', code: 'products_failed')),
    );
    final cubit = AdminProductsCubit(repository: repository);
    addTearDown(cubit.close);

    await cubit.load();
    expect(cubit.state.status, AdminProductsStatus.error);
    expect(cubit.state.errorCode, 'products_failed');
    expect(cubit.state.errorMessage, 'diagnosis');
    expect(cubit.state.products, isEmpty);

    when(() => repository.getAllProducts())
        .thenAnswer((_) async => const Success([_p1]));
    await cubit.load();
    expect(cubit.state.status, AdminProductsStatus.ready);
    expect(cubit.state.errorCode, isNull);
    expect(cubit.state.errorMessage, isNull);
  });

  test('an empty catalog is a ready state', () async {
    when(() => repository.getAllProducts())
        .thenAnswer((_) async => const Success(<AdminProduct>[]));
    final cubit = AdminProductsCubit(repository: repository);
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.status, AdminProductsStatus.ready);
    expect(cubit.state.products, isEmpty);
  });

  test('state equality and copyWith keep Equatable semantics', () {
    const a = AdminProductsState();
    expect(a, const AdminProductsState());
    expect(a.copyWith(status: AdminProductsStatus.loading), isNot(a));
    expect(
      a.copyWith(status: AdminProductsStatus.loading).status,
      AdminProductsStatus.loading,
    );
  });
}
