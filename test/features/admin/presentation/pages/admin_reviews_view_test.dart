import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_reviews_port.dart';
import 'package:al_batal_elite/features/admin/presentation/pages/admin_reviews_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _PendingRow = PendingReviewRow;

class _FakeReviewsPort implements AdminReviewsPort {
  Result<List<_PendingRow>> result = const Success(<_PendingRow>[]);
  int fetchCalls = 0;
  final List<(String, String)> statusWrites = [];
  final List<(String, String)> replyWrites = [];
  Result<void> replyResult = const Success(null);

  @override
  Future<Result<List<_PendingRow>>> fetchPendingReviews() async {
    fetchCalls++;
    return result;
  }

  @override
  Future<Result<void>> setReviewStatus(String id, String status) async {
    statusWrites.add((id, status));
    return const Success(null);
  }

  @override
  Future<Result<void>> replyToReview(String id, String reply) async {
    replyWrites.add((id, reply));
    return replyResult;
  }
}

void main() {
  late _FakeReviewsPort port;

  setUp(() {
    port = _FakeReviewsPort();
  });

  Widget harness() => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AdminReviewsPage(repository: port),
      );

  testWidgets('renders the pending queue, then moderates rows out of it',
      (tester) async {
    port.result = const Success(<_PendingRow>[
      (
        id: 'r-1',
        product: 'Royal Silk',
        text: 'Beautiful fabric',
        rating: 4,
        adminReply: null,
        repliedAt: null,
      ),
      (
        id: 'r-2',
        product: 'Linen',
        text: 'Fast delivery',
        rating: 5,
        adminReply: null,
        repliedAt: null,
      ),
    ]);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.text('Review moderation'), findsOneWidget);
    expect(find.text('Beautiful fabric'), findsOneWidget);
    expect(find.text('Royal Silk · ★★★★'), findsOneWidget);
    expect(find.text('Linen · ★★★★★'), findsOneWidget);

    await tester.tap(find.byTooltip('Approve').first);
    await tester.pumpAndSettle();

    expect(port.statusWrites, [('r-1', 'approved')]);
    expect(find.text('Beautiful fabric'), findsNothing);
    expect(find.text('Fast delivery'), findsOneWidget);

    await tester.tap(find.byTooltip('Reject'));
    await tester.pumpAndSettle();

    expect(port.statusWrites, [
      ('r-1', 'approved'),
      ('r-2', 'rejected'),
    ]);
    expect(find.text('No reviews yet — be the first.'), findsOneWidget);
    expect(port.fetchCalls, 1);
  });

  // P2-09: the star glyphs are visual only; a screen reader hears the
  // localized star label instead of a row of star characters.
  testWidgets('star rating carries a spoken label (P2-09)', (tester) async {
    port.result = const Success(<_PendingRow>[
      (
        id: 'r-1',
        product: 'Royal Silk',
        text: 'Beautiful fabric',
        rating: 4,
        adminReply: null,
        repliedAt: null,
      ),
    ]);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == '4 stars',
      ),
      findsOneWidget,
    );
    expect(find.text('Royal Silk · ★★★★'), findsOneWidget);
  });

  testWidgets('pull-to-refresh reloads the queue', (tester) async {
    port.result = const Success(<_PendingRow>[
      (
        id: 'r-1',
        product: 'Silk',
        text: 'Nice',
        rating: 3,
        adminReply: null,
        repliedAt: null,
      ),
    ]);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    final indicator =
        tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
    await indicator.onRefresh();
    await tester.pumpAndSettle();

    expect(port.fetchCalls, 2);
    expect(find.text('Nice'), findsOneWidget);
  });

  testWidgets('failed load renders the error and a retry that recovers',
      (tester) async {
    port.result = const Failure(AppError('offline'));

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.text('offline'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    port.result = const Success(<_PendingRow>[
      (
        id: 'r-1',
        product: 'Silk',
        text: 'Recovered',
        rating: 5,
        adminReply: null,
        repliedAt: null,
      ),
    ]);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(port.fetchCalls, 2);
    expect(find.text('offline'), findsNothing);
    expect(find.text('Recovered'), findsOneWidget);
  });

  testWidgets('an empty queue renders the empty state', (tester) async {
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.text('No reviews yet — be the first.'), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsOneWidget);
  });

  testWidgets('the reply dialog prefills the saved reply and sends the edit',
      (tester) async {
    port.result = Success(<_PendingRow>[
      (
        id: 'r-1',
        product: 'Silk',
        text: 'Nice',
        rating: 5,
        adminReply: 'Thanks!',
        repliedAt: DateTime.utc(2026, 12, 3),
      ),
    ]);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    expect(find.text('Shop reply: Thanks!'), findsOneWidget);

    await tester.tap(find.byTooltip('Reply to review'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Thanks!');

    await tester.enterText(find.byType(TextField), '  Updated  ');
    await tester.tap(find.text('Send reply'));
    await tester.pumpAndSettle();

    expect(port.replyWrites, [('r-1', '  Updated  ')]);
    expect(find.text('Shop reply: Updated'), findsOneWidget);
  });

  testWidgets('cancelling the reply dialog writes nothing', (tester) async {
    port.result = const Success(<_PendingRow>[
      (
        id: 'r-1',
        product: 'Silk',
        text: 'Nice',
        rating: 5,
        adminReply: null,
        repliedAt: null,
      ),
    ]);

    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Reply to review'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(port.replyWrites, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
