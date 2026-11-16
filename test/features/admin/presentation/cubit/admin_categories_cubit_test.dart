import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_categories_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  late _MockAdminRepository repository;

  setUp(() {
    repository = _MockAdminRepository();
  });

  test('load emits loading then ready with the fetched categories', () async {
    const categories = [
      AdminCategory(id: 'c-1', name: 'Silk', isActive: true),
      AdminCategory(id: 'c-2', name: 'Wool', isActive: false),
    ];
    when(() => repository.getAllCategories())
        .thenAnswer((_) async => const Success(categories));
    final cubit = AdminCategoriesCubit(repository: repository);
    addTearDown(cubit.close);
    final states = <AdminCategoriesStatus>[];
    final sub = cubit.stream.listen((s) => states.add(s.status));

    await cubit.load();
    // Stream delivery is asynchronous; let the ready event reach the
    // listener before asserting the sequence.
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    expect(states, [
      AdminCategoriesStatus.loading,
      AdminCategoriesStatus.ready,
    ]);
    expect(cubit.state.status, AdminCategoriesStatus.ready);
    expect(cubit.state.categories, categories);
    expect(cubit.state.errorMessage, isNull);
    expect(cubit.state.errorCode, isNull);
  });

  test('load exposes the coded failure and a retry clears it', () async {
    when(() => repository.getAllCategories()).thenAnswer(
      (_) async =>
          const Failure(AppError('diagnosis only', code: 'catalog_failed')),
    );
    final cubit = AdminCategoriesCubit(repository: repository);
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.status, AdminCategoriesStatus.error);
    expect(cubit.state.errorCode, 'catalog_failed');
    expect(cubit.state.errorMessage, 'diagnosis only');
    expect(cubit.state.categories, isEmpty);

    when(() => repository.getAllCategories())
        .thenAnswer((_) async => const Success(<AdminCategory>[]));
    await cubit.load();

    expect(cubit.state.status, AdminCategoriesStatus.ready);
    expect(cubit.state.errorCode, isNull);
    expect(cubit.state.errorMessage, isNull);
  });

  test('an empty catalog is a ready state with no categories', () async {
    when(() => repository.getAllCategories())
        .thenAnswer((_) async => const Success(<AdminCategory>[]));
    final cubit = AdminCategoriesCubit(repository: repository);
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.status, AdminCategoriesStatus.ready);
    expect(cubit.state.categories, isEmpty);
  });

  test('state equality and copyWith keep Equatable semantics', () {
    const a = AdminCategoriesState();
    const b = AdminCategoriesState();
    expect(a, b);
    expect(a.copyWith(status: AdminCategoriesStatus.loading), isNot(a));
    expect(
      a.copyWith(status: AdminCategoriesStatus.loading).status,
      AdminCategoriesStatus.loading,
    );
  });
}
