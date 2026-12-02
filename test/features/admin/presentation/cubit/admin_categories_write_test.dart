import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/failure_codes.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_categories_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  late _MockAdminRepository repo;
  late AdminCategoriesCubit cubit;

  setUpAll(() {
    registerFallbackValue(0);
  });

  setUp(() {
    repo = _MockAdminRepository();
    cubit = AdminCategoriesCubit(repository: repo);
    addTearDown(cubit.close);
    when(() => repo.getAllCategories()).thenAnswer(
      (_) async => const Success([
        AdminCategory(id: 'c1', name: 'Silk', isActive: true, slug: 'silk'),
      ]),
    );
  });

  test('create reloads the directory and reports success', () async {
    when(() => repo.adminCreateCategory(
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          sortOrder: any(named: 'sortOrder'),
        )).thenAnswer((_) async => const Success('c2'));

    final ok = await cubit.createCategory(name: 'Velvet', sortOrder: 2);

    expect(ok, isTrue);
    verify(() => repo.adminCreateCategory(
          name: 'Velvet',
          slug: null,
          sortOrder: 2,
        )).called(1);
    verify(() => repo.getAllCategories()).called(1);
    expect(cubit.state.categories, hasLength(1));
  });

  test('a rejected create keeps the list and exposes a save error', () async {
    await cubit.load();
    when(() => repo.adminCreateCategory(
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          sortOrder: any(named: 'sortOrder'),
        )).thenAnswer((_) async => const Failure(
          AppError('duplicate', code: kAdminCategorySaveFailed),
        ));

    final ok = await cubit.createCategory(name: 'Silk');

    expect(ok, isFalse);
    expect(cubit.state.saveError, 'duplicate');
    expect(cubit.state.saveErrorCode, kAdminCategorySaveFailed);
    expect(cubit.state.status, AdminCategoriesStatus.ready);
    expect(cubit.state.categories.single.name, 'Silk');
  });

  test('update sends the five writable fields', () async {
    await cubit.load();
    when(() => repo.adminUpdateCategory(
          id: any(named: 'id'),
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          isActive: any(named: 'isActive'),
          sortOrder: any(named: 'sortOrder'),
        )).thenAnswer((_) async => const Success(null));

    final ok = await cubit.updateCategory(
      id: 'c1',
      name: 'Silk Satin',
      slug: 'silk-satin',
      isActive: false,
      sortOrder: 5,
    );

    expect(ok, isTrue);
    verify(() => repo.adminUpdateCategory(
          id: 'c1',
          name: 'Silk Satin',
          slug: 'silk-satin',
          isActive: false,
          sortOrder: 5,
        )).called(1);
  });

  test('update failure sets the save error and reload is skipped', () async {
    when(() => repo.adminUpdateCategory(
              id: any(named: 'id'),
              name: any(named: 'name'),
              slug: any(named: 'slug'),
              isActive: any(named: 'isActive'),
              sortOrder: any(named: 'sortOrder'),
            ))
        .thenAnswer((_) async =>
            const Failure(AppError('nope', code: kAdminCategorySaveFailed)));

    final ok = await cubit.updateCategory(
      id: 'c1',
      name: 'Silk',
      slug: 'silk',
      isActive: true,
      sortOrder: 0,
    );

    expect(ok, isFalse);
    expect(cubit.state.saveError, 'nope');
    verifyNever(() => repo.getAllCategories());
  });

  test('clearSaveError resets only the write error', () async {
    await cubit.load();
    when(() => repo.adminCreateCategory(
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          sortOrder: any(named: 'sortOrder'),
        )).thenAnswer((_) async => const Failure(AppError('x', code: 'any')));
    await cubit.createCategory(name: 'Silk');

    cubit.clearSaveError();

    expect(cubit.state.saveError, isNull);
    expect(cubit.state.saveErrorCode, isNull);
    expect(cubit.state.categories, hasLength(1));
  });
}
