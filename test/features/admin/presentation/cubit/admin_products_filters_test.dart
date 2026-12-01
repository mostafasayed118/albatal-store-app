import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_catalog.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_products_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

AdminProduct _product({
  required String id,
  required String name,
  required String slug,
  required int priceMinor,
  required bool active,
}) =>
    AdminProduct(
      id: id,
      name: name,
      slug: slug,
      categoryId: 'cat',
      categoryName: 'Silk',
      basePrice: Money(priceMinor),
      isActive: active,
    );

void main() {
  late _MockAdminRepository repo;

  setUp(() {
    repo = _MockAdminRepository();
  });

  final products = [
    _product(
        id: 'p1',
        name: 'Emerald Silk',
        slug: 'emerald-silk',
        priceMinor: 90000,
        active: true),
    _product(
        id: 'p2',
        name: 'Navy Velvet',
        slug: 'navy-velvet',
        priceMinor: 45000,
        active: false),
    _product(
        id: 'p3',
        name: 'Ivory Cotton',
        slug: 'ivory-cotton',
        priceMinor: 60000,
        active: true),
  ];

  Future<AdminProductsCubit> loaded() async {
    when(() => repo.getAllProducts())
        .thenAnswer((_) async => Success(products));
    final cubit = AdminProductsCubit(repository: repo);
    await cubit.load();
    return cubit;
  }

  test('default view keeps the server order', () async {
    final cubit = await loaded();
    expect(cubit.state.visibleProducts.map((p) => p.id), ['p1', 'p2', 'p3']);
  });

  test('status filter splits published from draft', () async {
    final cubit = await loaded();

    cubit.setStatusFilter(AdminProductStatusFilter.published);
    expect(cubit.state.visibleProducts.map((p) => p.id), ['p1', 'p3']);

    cubit.setStatusFilter(AdminProductStatusFilter.draft);
    expect(cubit.state.visibleProducts.single.id, 'p2');

    cubit.setStatusFilter(AdminProductStatusFilter.all);
    expect(cubit.state.visibleProducts, hasLength(3));
  });

  test('search matches name and slug without case sensitivity', () async {
    final cubit = await loaded();

    cubit.setSearch('velvet');
    expect(cubit.state.visibleProducts.single.id, 'p2');

    cubit.setSearch('IVORY');
    expect(cubit.state.visibleProducts.single.id, 'p3');

    cubit.setSearch('   ');
    expect(cubit.state.visibleProducts, hasLength(3));
  });

  test('sorts by name and by price in both directions', () async {
    final cubit = await loaded();

    cubit.setSort(AdminProductSort.nameAZ);
    expect(cubit.state.visibleProducts.map((p) => p.name),
        ['Emerald Silk', 'Ivory Cotton', 'Navy Velvet']);

    cubit.setSort(AdminProductSort.priceHighToLow);
    expect(cubit.state.visibleProducts.map((p) => p.id), ['p1', 'p3', 'p2']);

    cubit.setSort(AdminProductSort.priceLowToHigh);
    expect(cubit.state.visibleProducts.map((p) => p.id), ['p2', 'p3', 'p1']);
  });

  test('filters compose and are not mutated by sorting', () async {
    final cubit = await loaded();

    cubit.setStatusFilter(AdminProductStatusFilter.published);
    cubit.setSearch('i');
    cubit.setSort(AdminProductSort.priceLowToHigh);

    expect(cubit.state.visibleProducts.map((p) => p.id), ['p3', 'p1']);
    // The source list keeps its original order after visibleProducts sorts
    // its own copy.
    expect(cubit.state.products.map((p) => p.id), ['p1', 'p2', 'p3']);
  });

  test('setters ignore redundant values', () async {
    final cubit = await loaded();
    final before = cubit.state;

    cubit.setStatusFilter(AdminProductStatusFilter.all);
    cubit.setSort(AdminProductSort.asLoaded);
    cubit.setSearch('');

    expect(cubit.state, same(before));
  });

  test('a reload keeps the active filters', () async {
    final cubit = await loaded();
    cubit.setStatusFilter(AdminProductStatusFilter.published);

    when(() => repo.getAllProducts())
        .thenAnswer((_) async => Success([products[2]]));
    await cubit.load();

    expect(cubit.state.visibleProducts.single.id, 'p3');
    expect(cubit.state.statusFilter, AdminProductStatusFilter.published);
  });
}
