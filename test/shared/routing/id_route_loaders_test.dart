import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/core/entities/order.dart';
import 'package:al_batal_elite/core/entities/product.dart';
import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/storefront/domain/entities/product_review.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/orders_repository.dart';
import 'package:al_batal_elite/features/storefront/domain/repositories/reviews_repository.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/order_invoice_loader_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/product_reviews_loader_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/customer_invoice_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/reviews_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/reviews/review_tile.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/components/feedback_view.dart';
import 'package:al_batal_elite/shared/routing/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeReviewsRepository implements ReviewsRepository {
  _FakeReviewsRepository(this._results);

  final List<Result<List<ProductReview>>> _results;
  int fetches = 0;
  String? fetchedProductId;

  @override
  Future<Result<List<ProductReview>>> fetchForProduct(String productId) async {
    fetchedProductId = productId;
    final index = fetches < _results.length ? fetches : _results.length - 1;
    fetches++;
    return _results[index];
  }

  @override
  Future<Result<ProductReview>> submit({
    required String productId,
    required int rating,
    required String text,
    List<int>? photoBytes,
  }) async =>
      const Failure(AppError('unused'));
}

final class _FakeOrdersRepository implements OrdersRepository {
  _FakeOrdersRepository(this.orders);

  final List<Order> orders;
  int reads = 0;

  @override
  Future<Result<List<Order>>> readOrders() async {
    reads++;
    return Success(orders);
  }

  @override
  Future<Result<void>> cancelOrder(String orderId) async => const Success(null);
}

final class _ThrowingReviewsRepository implements ReviewsRepository {
  @override
  Future<Result<List<ProductReview>>> fetchForProduct(String productId) async =>
      throw StateError('boom');

  @override
  Future<Result<ProductReview>> submit({
    required String productId,
    required int rating,
    required String text,
    List<int>? photoBytes,
  }) async =>
      const Failure(AppError('unused'));
}

final class _ThrowingOrdersRepository implements OrdersRepository {
  @override
  Future<Result<List<Order>>> readOrders() async => throw StateError('boom');

  @override
  Future<Result<void>> cancelOrder(String orderId) async => const Success(null);
}

ProductReview _review(String productId) => ProductReview(
      id: 'r1',
      productId: productId,
      authorName: 'Mona',
      rating: 5,
      text: 'Lovely fabric',
      createdAt: DateTime(2026, 1, 1),
    );

Order _order() => Order(
      id: 'ord-inv-1',
      items: const [
        CartItem(
          product: Product(
            id: 'p1',
            name: 'Royal Emerald Silk',
            category: 'Silk',
            price: Money.egp(1290),
            imageColor: 0xFF176B57,
          ),
          color: 'Emerald',
          length: '2m',
          quantity: 2,
        ),
      ],
      subtotal: const Money.egp(2580),
      shipping: const Money.egp(75),
      total: const Money.egp(2655),
      status: OrderStatus.paid,
      placedAt: DateTime(2026, 11, 20),
      paymentMethod: 'Card',
      address: const Address(
        id: 'a1',
        recipient: 'Ahmed Mansour',
        line: '12 El Tahrir St',
        city: 'Cairo',
        country: 'Egypt',
      ),
    );

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

/// Mirrors the composition root in `route_pages.dart`: the loader cubit
/// is provided by a keyed BlocProvider that starts the load on create.
Widget _reviewsEntry(ReviewsRepository repo, String productId) => _app(
      BlocProvider(
        key: ValueKey('reviews-$productId'),
        create: (_) => ProductReviewsLoaderCubit(repo)..load(productId),
        child: const ReviewsLoaderPage(),
      ),
    );

Widget _invoiceEntry(OrdersRepository repo, String orderId) => _app(
      BlocProvider(
        key: ValueKey('order-invoice-$orderId'),
        create: (_) => OrderInvoiceLoaderCubit(repo)..load(orderId),
        child: const OrderInvoiceLoaderPage(),
      ),
    );

void main() {
  group('id-in-path route factories (P2-24)', () {
    test('orderInvoiceFor percent-encodes the id segment', () {
      expect(Routes.orderInvoiceFor('ord/1'), '/order-invoice/ord%2F1');
      expect(Routes.orderInvoiceFor('ord-1'), '/order-invoice/ord-1');
    });

    test('reviewsFor percent-encodes the product id segment', () {
      expect(Routes.reviewsFor('p 1'), '/reviews/p%201');
      expect(Routes.reviewsFor('p-1'), '/reviews/p-1');
    });
  });

  group('ReviewsLoaderPage (P2-24)', () {
    testWidgets('fetches by product id and renders the reviews',
        (tester) async {
      final repo = _FakeReviewsRepository([
        Success([_review('p1')])
      ]);

      await tester.pumpWidget(
        _reviewsEntry(repo, 'p1'),
      );
      await tester.pumpAndSettle();

      expect(repo.fetchedProductId, 'p1');
      expect(find.byType(ReviewsPage), findsOneWidget);
      expect(find.byType(ReviewTile), findsOneWidget);
    });

    testWidgets('a failed fetch shows the error state and retry refetches',
        (tester) async {
      final repo = _FakeReviewsRepository([
        const Failure(AppError('boom')),
        Success([_review('p1')]),
      ]);

      await tester.pumpWidget(
        _reviewsEntry(repo, 'p1'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FeedbackView), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(repo.fetches, 1);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(repo.fetches, 2);
      expect(find.byType(ReviewTile), findsOneWidget);
    });

    testWidgets('a throwing fetch shows the error state, not endless loading',
        (tester) async {
      await tester.pumpWidget(
        _reviewsEntry(_ThrowingReviewsRepository(), 'p1'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FeedbackView), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a product id change refetches for the new product',
        (tester) async {
      final repo = _FakeReviewsRepository([
        Success([_review('p1')]),
        Success([_review('p2')]),
      ]);

      await tester.pumpWidget(
        _reviewsEntry(repo, 'p1'),
      );
      await tester.pumpAndSettle();
      expect(repo.fetchedProductId, 'p1');

      await tester.pumpWidget(
        _reviewsEntry(repo, 'p2'),
      );
      await tester.pumpAndSettle();

      expect(repo.fetches, 2);
      expect(repo.fetchedProductId, 'p2');
      expect(find.byType(ReviewTile), findsOneWidget);
    });
  });

  group('OrderInvoiceLoaderPage (P2-24)', () {
    testWidgets('resolves the order by id and renders the invoice',
        (tester) async {
      await tester.pumpWidget(
        _invoiceEntry(_FakeOrdersRepository([_order()]), 'ord-inv-1'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomerInvoicePage), findsOneWidget);
      expect(find.text('#ord-inv-1'), findsOneWidget);
    });

    testWidgets('an unknown order id shows the error state', (tester) async {
      await tester.pumpWidget(
        _invoiceEntry(_FakeOrdersRepository([_order()]), 'missing'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FeedbackView), findsOneWidget);
      expect(find.byType(CustomerInvoicePage), findsNothing);
    });

    testWidgets('a throwing read shows the error state, not endless loading',
        (tester) async {
      await tester.pumpWidget(
        _invoiceEntry(_ThrowingOrdersRepository(), 'ord-inv-1'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FeedbackView), findsOneWidget);
      expect(find.byType(CustomerInvoicePage), findsNothing);
    });

    testWidgets('an order id change refetches and re-resolves', (tester) async {
      final repo = _FakeOrdersRepository([_order()]);

      await tester.pumpWidget(
        _invoiceEntry(repo, 'ord-inv-1'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CustomerInvoicePage), findsOneWidget);

      await tester.pumpWidget(
        _invoiceEntry(repo, 'missing'),
      );
      await tester.pumpAndSettle();

      expect(repo.reads, 2);
      expect(find.byType(CustomerInvoicePage), findsNothing);
      expect(find.byType(FeedbackView), findsOneWidget);
    });
  });
}
