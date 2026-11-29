import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/cart_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/cart_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _product = Product(
  id: 'silk-01',
  name: 'Royal Emerald Silk',
  category: 'Silk',
  price: Money.egp(1290),
  imageColor: 0xFF176B57,
  stock: {'Emerald-2m': 8},
);

final class _CartRepo implements CartRepository {
  _CartRepo(this.items);

  List<CartItem> items;

  @override
  Future<Result<List<CartItem>>> readCart(ProductLookup productForId) async =>
      Success(List.of(items));

  @override
  Future<Result<void>> writeCart(List<CartItem> items) async {
    this.items = List.of(items);
    return const Success(null);
  }
}

Widget _app(CartCubit cart) => BlocProvider.value(
      value: cart,
      child: MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: GoRouter(
          initialLocation: '/cart',
          routes: [
            GoRoute(
                path: '/cart', builder: (_, __) => CartPage(key: UniqueKey())),
          ],
        ),
      ),
    );

CartItem _item(int quantity) => CartItem(
      product: _product,
      color: 'Emerald',
      length: '2m',
      quantity: quantity,
    );

void main() {
  testWidgets('cart header shows a live count and the bin clears the cart',
      (tester) async {
    final repo = _CartRepo([_item(2)]);
    final cart = CartCubit(repo);
    addTearDown(cart.close);
    await cart.restore();
    await tester.pumpWidget(_app(cart));
    await tester.pumpAndSettle();

    expect(find.text('2 items in cart'), findsOneWidget);
    expect(find.byKey(const ValueKey('cartClear')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cartClear')));
    await tester.pumpAndSettle();

    expect(cart.state.items, isEmpty);
    expect(find.byKey(const ValueKey('cartClear')), findsNothing);
    expect(find.text('Start shopping'), findsOneWidget);
  });

  testWidgets('any non-empty promo code is accepted without a discount',
      (tester) async {
    final repo = _CartRepo([_item(1)]);
    final cart = CartCubit(repo);
    addTearDown(cart.close);
    await cart.restore();
    await tester.pumpWidget(_app(cart));
    await tester.pumpAndSettle();

    final total = cart.state.total;
    expect(find.byKey(const ValueKey('cartPromoApply')), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('cartPromoField')), 'welcome10');
    await tester.tap(find.byKey(const ValueKey('cartPromoApply')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cartPromoRemove')), findsOneWidget);
    expect(find.byKey(const ValueKey('cartPromoApply')), findsNothing);
    expect(cart.state.total, total);
    expect(cart.state.items, hasLength(1));
  });

  testWidgets('blank code is rejected and remove resets the field',
      (tester) async {
    final repo = _CartRepo([_item(1)]);
    final cart = CartCubit(repo);
    addTearDown(cart.close);
    await cart.restore();
    await tester.pumpWidget(_app(cart));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('cartPromoField')), '   ');
    await tester.tap(find.byKey(const ValueKey('cartPromoApply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cartPromoRemove')), findsNothing);
    expect(find.byKey(const ValueKey('cartPromoApply')), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('cartPromoField')), 'SAVE');
    await tester.tap(find.byKey(const ValueKey('cartPromoApply')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cartPromoRemove')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cartPromoRemove')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cartPromoApply')), findsOneWidget);
  });
}
