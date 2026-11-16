import 'dart:async';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_product_edit_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

const _categories = [
  AdminCategory(id: 'c-1', name: 'Silk', isActive: true),
  AdminCategory(id: 'c-2', name: 'Wool', isActive: true),
];

const _product = AdminProduct(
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

  AdminProductEditCubit buildCubit({String? selectedCategoryId}) =>
      AdminProductEditCubit(
        repository: repository,
        selectedCategoryId: selectedCategoryId,
      );

  setUp(() {
    registerFallbackValue(const Money(0));
    repository = _MockAdminRepository();
    when(() => repository.getAllCategories())
        .thenAnswer((_) async => const Success(_categories));
    when(() => repository.getProductById(any()))
        .thenAnswer((_) async => const Success(_product));
    when(() => repository.adminUpsertProduct(
          id: any(named: 'id'),
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          description: any(named: 'description'),
          composition: any(named: 'composition'),
          care: any(named: 'care'),
          origin: any(named: 'origin'),
          widthCm: any(named: 'widthCm'),
          gsm: any(named: 'gsm'),
          sellByLength: any(named: 'sellByLength'),
          minCutMeters: any(named: 'minCutMeters'),
          categoryId: any(named: 'categoryId'),
          basePrice: any(named: 'basePrice'),
          isActive: any(named: 'isActive'),
        )).thenAnswer((_) async => const Success('p-1'));
  });

  test('loadCategories preselects the first category when none is selected',
      () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);

    await cubit.loadCategories();

    expect(cubit.state.loadingCategories, isFalse);
    expect(cubit.state.categories, _categories);
    expect(cubit.state.selectedCategoryId, 'c-1');
  });

  test('a vanished selection is appended so the edit can still save', () async {
    final cubit = buildCubit(selectedCategoryId: 'gone');
    addTearDown(cubit.close);

    await cubit.loadCategories();

    expect(cubit.state.selectedCategoryId, 'gone');
    expect(cubit.state.categories.map((c) => c.id), contains('gone'));
  });

  test('a failed categories load degrades to the current selection', () async {
    when(() => repository.getAllCategories())
        .thenAnswer((_) async => const Failure(AppError('nope')));
    final cubit = buildCubit(selectedCategoryId: 'c-9');
    addTearDown(cubit.close);

    await cubit.loadCategories();

    expect(cubit.state.categories, hasLength(1));
    expect(cubit.state.categories.single.id, 'c-9');
    expect(cubit.state.selectedCategoryId, 'c-9');
  });

  test('loadProduct returns the row and clears the loading flag', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);

    final loaded = await cubit.loadProduct('p-1');

    expect(loaded.product, _product);
    expect(loaded.failureCode, isNull);
    expect(cubit.state.loadingProduct, isFalse);
  });

  test('a failed product fetch returns failure details', () async {
    when(() => repository.getProductById('p-1')).thenAnswer(
      (_) async => const Failure(AppError('missing', code: 'product_missing')),
    );
    final cubit = buildCubit();
    addTearDown(cubit.close);

    final loaded = await cubit.loadProduct('p-1');

    expect(loaded.product, isNull);
    expect(loaded.failureCode, 'product_missing');
    expect(loaded.failureMessage, 'missing');
    expect(cubit.state.loadingProduct, isFalse);
  });

  test('selectCategory updates the selection', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);
    cubit.selectCategory('c-2');
    expect(cubit.state.selectedCategoryId, 'c-2');
  });

  test('saveProduct succeeds and clears submitting', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);

    final result = await cubit.saveProduct(
      id: 'p-1',
      name: 'Name',
      slug: 'slug',
      sellByLength: false,
      categoryId: 'c-1',
      basePrice: const Money(129000),
      isActive: true,
    );

    expect(result, isA<Success<String>>());
    expect(cubit.state.submitting, isFalse);
  });

  test('a failed save propagates the coded Failure', () async {
    when(() => repository.adminUpsertProduct(
          id: any(named: 'id'),
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          description: any(named: 'description'),
          composition: any(named: 'composition'),
          care: any(named: 'care'),
          origin: any(named: 'origin'),
          widthCm: any(named: 'widthCm'),
          gsm: any(named: 'gsm'),
          sellByLength: any(named: 'sellByLength'),
          minCutMeters: any(named: 'minCutMeters'),
          categoryId: any(named: 'categoryId'),
          basePrice: any(named: 'basePrice'),
          isActive: any(named: 'isActive'),
        )).thenAnswer(
      (_) async =>
          const Failure(AppError('bounced', code: 'product_save_failed')),
    );
    final cubit = buildCubit();
    addTearDown(cubit.close);

    final result = await cubit.saveProduct(
      id: null,
      name: 'Name',
      slug: 'slug',
      sellByLength: false,
      categoryId: 'c-1',
      basePrice: const Money(129000),
      isActive: true,
    );

    expect(result, isA<Failure<String>>());
    expect((result as Failure).error.code, 'product_save_failed');
    expect(cubit.state.submitting, isFalse);
  });

  test('a second save while one is in flight is rejected', () async {
    final completer = Completer<Result<String>>();
    when(() => repository.adminUpsertProduct(
          id: any(named: 'id'),
          name: any(named: 'name'),
          slug: any(named: 'slug'),
          description: any(named: 'description'),
          composition: any(named: 'composition'),
          care: any(named: 'care'),
          origin: any(named: 'origin'),
          widthCm: any(named: 'widthCm'),
          gsm: any(named: 'gsm'),
          sellByLength: any(named: 'sellByLength'),
          minCutMeters: any(named: 'minCutMeters'),
          categoryId: any(named: 'categoryId'),
          basePrice: any(named: 'basePrice'),
          isActive: any(named: 'isActive'),
        )).thenAnswer((_) => completer.future);
    final cubit = buildCubit();
    addTearDown(cubit.close);

    final first = cubit.saveProduct(
      id: null,
      name: 'Name',
      slug: 'slug',
      sellByLength: false,
      categoryId: 'c-1',
      basePrice: const Money(129000),
      isActive: true,
    );
    final second = await cubit.saveProduct(
      id: null,
      name: 'Other',
      slug: 'other',
      sellByLength: false,
      categoryId: 'c-1',
      basePrice: const Money(129000),
      isActive: true,
    );
    expect(second, isA<Failure<String>>());
    expect((second as Failure).error.code, 'product_save_in_flight');
    completer.complete(const Success('p-2'));
    await first;
  });

  test('state equality and copyWith keep Equatable semantics', () {
    const a = AdminProductEditState();
    expect(a, const AdminProductEditState());
    expect(a.copyWith(submitting: true), isNot(a));
    expect(a.copyWith(submitting: true).submitting, isTrue);
  });
}
