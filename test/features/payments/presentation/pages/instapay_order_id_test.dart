import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/payments/presentation/pages/instapay_instructions_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/routing/payment_route_args.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../helpers/instapay_stub.dart';

/// Router-backed harness: the page's status listener calls
/// `context.canPop()`, which requires a GoRouter in scope.
Widget _harness(Widget page) {
  final router = GoRouter(
    initialLocation: '/test',
    routes: [GoRoute(path: '/test', builder: (_, __) => page)],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: router,
  );
}

void main() {
  group('InstapayInstructionsPage typed-args session resume (P1-08)', () {
    late InstapayStub stub;

    setUp(() {
      stub = InstapayStub(
        initiation: const InstapayReady(instructions: readyInstructions),
      );
    });

    tearDown(() async {
      await stub.watchController.close();
    });

    testWidgets('args order id resumes the session and renders instructions',
        (tester) async {
      await tester.pumpWidget(_harness(InstapayInstructionsPage(
        args: const InstapayInstructionsArgs(
          orderId: 'ord-resumed',
          total: Money.egp(100),
        ),
        paymentService: stub,
      )));
      await tester.pump();
      await tester.pump();

      // The page-owned cubit re-initiated by order id (idempotent
      // server-side) and rendered the server-derived instructions —
      // no shared cubit and no session-missing dead end.
      expect(stub.initiateOrderIds, ['ord-resumed']);
      expect(find.text('instapay@merchant'), findsOneWidget);
      expect(find.text('Payment session not found'), findsNothing);
      expect(stub.watchController.hasListener, isTrue);

      // Disposing the page closes the owned cubit (cancelling its
      // watch timer) so the test's pending-timer invariant holds.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('args without a payment service keep the error body',
        (tester) async {
      await tester.pumpWidget(_harness(const InstapayInstructionsPage(
        args: InstapayInstructionsArgs(
          orderId: 'ord-1',
          total: Money.egp(100),
        ),
      )));
      await tester.pump();

      expect(find.text('Payment session not found'), findsOneWidget);
      expect(stub.initiateOrderIds, isEmpty);
    });

    testWidgets('a blank order id keeps the error body', (tester) async {
      await tester.pumpWidget(_harness(InstapayInstructionsPage(
        args: const InstapayInstructionsArgs(
          orderId: '   ',
          total: Money.egp(100),
        ),
        paymentService: stub,
      )));
      await tester.pump();

      expect(find.text('Payment session not found'), findsOneWidget);
      expect(stub.initiateOrderIds, isEmpty);
    });

    testWidgets('neither args nor service keeps the error body',
        (tester) async {
      await tester.pumpWidget(_harness(const InstapayInstructionsPage()));
      await tester.pump();

      expect(find.text('Payment session not found'), findsOneWidget);
    });
  });
}
