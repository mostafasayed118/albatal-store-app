import 'dart:async';

import 'package:al_batal_elite/features/storefront/domain/entities/product_review.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/reviews_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/widgets/reviews/review_tile.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Widget _app(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('a rating of four renders exactly four filled stars',
      (tester) async {
    final review = ProductReview(
      id: 'r1',
      productId: 'p1',
      authorName: 'Fixture Reviewer',
      rating: 4,
      text: 'Four star fabric',
      createdAt: DateTime.utc(2026, 11, 22),
    );

    await tester.pumpWidget(_app(ReviewTile(review: review)));
    await tester.pump();

    expect(find.byIcon(Icons.star), findsNWidgets(4));
    expect(find.byIcon(Icons.star_border), findsOneWidget);
  });

  testWidgets('the standalone reviews route is read-only', (tester) async {
    final review = ProductReview(
      id: 'r1',
      productId: 'p1',
      authorName: 'Fixture Reviewer',
      rating: 4,
      text: 'Four star fabric',
      createdAt: DateTime.utc(2026, 11, 22),
    );

    await tester.pumpWidget(
        _app(ReviewsPage(reviews: [review], productName: 'Italian Silk')));
    await tester.pumpAndSettle();

    expect(find.byType(ReviewsPage), findsOneWidget);
    expect(find.text('Italian Silk'), findsOneWidget);
    expect(find.byType(ReviewTile), findsOneWidget);
    expect(find.text('Write a review'), findsNothing);
  });

  testWidgets('the back button pops the reviews route', (tester) async {
    final router = GoRouter(
      initialLocation: '/host',
      routes: [
        GoRoute(path: '/host', builder: (_, __) => const SizedBox()),
        GoRoute(
          path: '/reviews',
          builder: (_, __) => const ReviewsPage(reviews: []),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ));
    await tester.pumpAndSettle();
    unawaited(router.push('/reviews'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButtonIcon));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/host');
  });
}
