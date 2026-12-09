import 'dart:typed_data';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/payments/presentation/cubit/payment_cubit.dart';
import 'package:al_batal_elite/features/payments/presentation/pages/instapay_instructions_page.dart';
import 'package:al_batal_elite/features/payments/presentation/pages/payment_method_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/routing/payment_route_args.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../../../../fixtures/products_data.dart';
import '../../../../helpers/instapay_stub.dart';
import '../../../../helpers/memory_storefront_persistence.dart';
import '../../../../helpers/proof_image_picker_platform_fake.dart';

void main() {
  group('InstaPay client flow — widgets', () {
    late InstapayStub stub;
    late PaymentCubit cubit;
    late CartCubit cart;
    late ImagePickerPlatform originalPlatform;
    late ProofImagePickerPlatformFake pickerPlatform;

    setUp(() {
      stub = InstapayStub(
        initiation: const InstapayReady(instructions: readyInstructions),
      );
      cubit = buildReadyCubit(stub);
      cart = CartCubit(MemoryStorefrontPersistence())
        ..add(products.first, color: 'Emerald', length: '2m', quantity: 1);
      originalPlatform = ImagePickerPlatform.instance;
      pickerPlatform = ProofImagePickerPlatformFake();
      ImagePickerPlatform.instance = pickerPlatform;
    });

    tearDown(() async {
      ImagePickerPlatform.instance = originalPlatform;
      await stub.watchController.close();
    });

    GoRouter router() => GoRouter(
          initialLocation: '/payment-method',
          routes: [
            GoRoute(
              path: '/payment-method',
              builder: (_, __) => BlocProvider.value(
                value: cart,
                child: PaymentMethodPage(
                  paymentCubit: cubit,
                  args: const PaymentMethodArgs(
                    orderId: 'ord-server-123',
                    total: Money(129000),
                    customerEmail: 'a@b.c',
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/instapay-instructions',
              builder: (_, s) => InstapayInstructionsPage(
                args: s.extra as InstapayInstructionsArgs,
                paymentService: stub,
              ),
            ),
          ],
        );

    Widget harness() => MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router(),
        );

    testWidgets(
        'method page offers InstaPay and routes to instructions by '
        'order id without a live cubit in extra', (tester) async {
      await tester.pumpWidget(harness());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('InstaPay'), findsOneWidget);
      expect(find.text('Pay with Card'), findsOneWidget);
      expect(find.text('Cash on Delivery'), findsOneWidget);

      await tester.tap(find.text('InstaPay'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Pay Now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Pay Now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));
      // Server-derived details are rendered — never client values.
      expect(find.text('instapay@merchant'), findsOneWidget);
      expect(find.text('1,290 EGP'), findsOneWidget);
      // The parent cubit initiated the session; the instructions page
      // then resumed it by order id through its own cubit (the server
      // initiate is idempotent, so both calls target the same order).
      expect(stub.initiateOrderIds, ['ord-1', 'ord-1']);
      expect(cubit.state.status, PaymentStatus.awaitingProof);
      expect(find.byType(InstapayInstructionsPage), findsOneWidget);

      // Stop the 15-min watch timer inside the test body — the
      // framework's pending-timer invariant fires before tearDown.
      // cancel() cancels the timer synchronously (first statement of
      // _stopWatching); awaiting close() here hangs on stream
      // teardown under the test fake-async zone.
      cubit.cancel();
    });

    testWidgets('submit stays disabled until a screenshot is attached',
        (tester) async {
      await tester.pumpWidget(harness());
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('InstaPay'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Pay Now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Pay Now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submit proof for review'),
      );
      expect(button.onPressed, isNull);
      expect(stub.proofCalls, isEmpty);

      cubit.cancel();
    });

    // Verifier P1-08 (2): the pop-outcome glue (instructions page pops
    // with InstapayInstructionsOutcome -> PaymentMethodPage shows the
    // mapped snackbar and re-arms) was previously untested end-to-end;
    // the bare-home harness in the instructions test discards results.
    testWidgets(
        'a failed proof submission pops back with a snackbar and a '
        're-armed method page', (tester) async {
      await tester.pumpWidget(harness());
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('InstaPay'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Pay Now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Pay Now'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('instapay@merchant'), findsOneWidget);
      expect(cubit.state.status, PaymentStatus.awaitingProof);

      pickerPlatform.file = XFile.fromData(
        Uint8List.fromList(const [1]),
        path: 'proof.jpg',
      );
      stub.proofResult =
          const PaymentFailed(message: 'x', code: 'proof_missing');

      await tester.ensureVisible(find.text('Attach transfer screenshot'));
      await tester.tap(find.text('Attach transfer screenshot'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Submit proof for review'));
      await tester.tap(find.text('Submit proof for review'));
      await tester.pumpAndSettle();

      // The instructions route popped back to the method page...
      expect(find.byType(InstapayInstructionsPage), findsNothing);
      // ...which surfaced the page-local failure (proof_missing maps to
      // the generic-failure copy) instead of swallowing the outcome...
      expect(find.text('Payment failed. Please try again.'), findsOneWidget);
      // ...and re-armed its cubit so the user can retry immediately.
      expect(cubit.state.status, PaymentStatus.selectingMethod);

      cubit.cancel();
    });
  });
}
