import 'dart:async';
import 'dart:typed_data';

import 'package:al_batal_elite/core/entities/money.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:al_batal_elite/features/payments/presentation/pages/instapay_instructions_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/routing/payment_route_args.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../../../../helpers/instapay_stub.dart';
import '../../../../helpers/proof_image_picker_platform_fake.dart';

Widget _routerHarness(GoRouter router) => MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    );

GoRouter _singlePageRouter(Widget page) => GoRouter(
      initialLocation: '/test',
      routes: [GoRoute(path: '/test', builder: (_, __) => page)],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InstapayStub stub;
  late ImagePickerPlatform originalPlatform;
  late ProofImagePickerPlatformFake pickerPlatform;

  setUp(() {
    stub = InstapayStub(
      initiation: const InstapayReady(instructions: readyInstructions),
    );
    originalPlatform = ImagePickerPlatform.instance;
    pickerPlatform = ProofImagePickerPlatformFake();
    ImagePickerPlatform.instance = pickerPlatform;
  });

  tearDown(() async {
    ImagePickerPlatform.instance = originalPlatform;
    await stub.watchController.close();
  });

  /// P1-08: the page owns its cubit and resumes the session by order
  /// id — tests drive it through the stub service, not an injected
  /// cubit. The stub initiation returns the server instructions.
  Widget page() => InstapayInstructionsPage(
        args: const InstapayInstructionsArgs(
          orderId: 'ord-1',
          total: Money.egp(1290),
        ),
        paymentService: stub,
      );

  Future<void> pumpPage(WidgetTester tester) async {
    final router = _singlePageRouter(page());
    addTearDown(router.dispose);
    await tester.pumpWidget(_routerHarness(router));
    await tester.pump();
    await tester.pump();
  }

  Future<GoRouter> pumpPushedPage(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, __) => const Scaffold(body: Text('home')),
        ),
        GoRoute(
          path: '/instapay',
          builder: (_, __) => page(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(_routerHarness(router));
    unawaited(router.push('/instapay'));
    await tester.pumpAndSettle();
    return router;
  }

  /// Unmounting the page closes its owned cubit, which cancels the
  /// 15-minute watch timer the framework would otherwise flag.
  Future<void> disposePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('copy button copies the server address and shows a snackbar',
      (tester) async {
    await pumpPage(tester);

    expect(find.text('instapay@merchant'), findsOneWidget);
    expect(stub.initiateOrderIds, ['ord-1']);

    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();

    expect(find.text('InstaPay address copied'), findsOneWidget);
    await disposePage(tester);
  });

  testWidgets('while the session resumes the page loads, not fails',
      (tester) async {
    // Hold initiation open: the owned cubit sits in `processing` with
    // no instructions yet. The pre-fix page rendered the failure body
    // ("Payment failed. You can retry.") for this whole window.
    final gate = Completer<InstapayInitiation>();
    stub.initiateGate = (_) => gate.future;
    await pumpPage(tester);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Payment failed. You can retry.'), findsNothing);
    expect(find.text('instapay@merchant'), findsNothing);

    gate.complete(const InstapayReady(instructions: readyInstructions));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('instapay@merchant'), findsOneWidget);
    await disposePage(tester);
  });

  testWidgets('cancelled pick leaves the submit button disabled',
      (tester) async {
    await pumpPage(tester);
    pickerPlatform.file = null;

    await tester.ensureVisible(find.text('Attach transfer screenshot'));
    await tester.tap(find.text('Attach transfer screenshot'));
    await tester.pumpAndSettle();

    expect(find.text('Screenshot attached'), findsNothing);
    final submit = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(submit.onPressed, isNull);
    expect(pickerPlatform.calls, 1);
    await disposePage(tester);
  });

  testWidgets('a reference longer than 64 characters is rejected locally',
      (tester) async {
    await pumpPage(tester);
    pickerPlatform.file = XFile.fromData(
      Uint8List.fromList(const [1]),
      path: 'proof.png',
    );

    await tester.ensureVisible(find.text('Attach transfer screenshot'));
    await tester.tap(find.text('Attach transfer screenshot'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.text = 'x' * 65;
    await tester.ensureVisible(find.text('Submit proof for review'));
    await tester.tap(find.text('Submit proof for review'));
    await tester.pump();

    expect(
      find.text(
          'The reference is too long. Please keep it under 64 characters.'),
      findsOneWidget,
    );
    expect(stub.proofCalls, isEmpty);
    await disposePage(tester);
  });

  testWidgets('picked screenshot attaches and a valid submit is recorded',
      (tester) async {
    await pumpPage(tester);
    pickerPlatform.file = XFile.fromData(
      Uint8List.fromList(const [1, 2, 3, 4]),
      path: 'proof.png',
    );

    await tester.ensureVisible(find.text('Attach transfer screenshot'));
    await tester.tap(find.text('Attach transfer screenshot'));
    await tester.pumpAndSettle();

    expect(find.text('Screenshot attached'), findsOneWidget);
    expect(find.text('proof.png'), findsOneWidget);

    final field = tester.widget<TextField>(find.byType(TextField));
    field.controller!.text = '  TX-1  ';
    await tester.ensureVisible(find.text('Submit proof for review'));
    await tester.tap(find.text('Submit proof for review'));
    await tester.pumpAndSettle();

    expect(stub.proofCalls, hasLength(1));
    expect(stub.proofCalls.single['order_id'], 'ord-1');
    expect(stub.proofCalls.single['file_ext'], 'png');
    expect(stub.proofCalls.single['bytes'], const [1, 2, 3, 4]);
    expect(stub.proofCalls.single['reference'], 'TX-1');
    expect(find.text('Proof submitted — we will review it shortly'),
        findsOneWidget);
    expect(
      find.text(
        'Your payment stays pending until we review the proof. You can safely '
        'leave this page — the status appears in your orders.',
      ),
      findsOneWidget,
    );

    await disposePage(tester);
  });

  testWidgets(
      'a failed proof submission pops the page for the parent to report',
      (tester) async {
    await pumpPushedPage(tester);
    pickerPlatform.file = XFile.fromData(
      Uint8List.fromList(const [1]),
      path: 'proof.jpg',
    );
    stub.proofResult = const PaymentFailed(message: 'x', code: 'proof_missing');

    await tester.ensureVisible(find.text('Attach transfer screenshot'));
    await tester.tap(find.text('Attach transfer screenshot'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit proof for review'));
    await tester.tap(find.text('Submit proof for review'));
    await tester.pumpAndSettle();

    expect(find.byType(InstapayInstructionsPage), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  for (final entry in const <String, PaymentResult>{
    'success': PaymentSuccess(
      transactionId: 'txn-1',
      amount: Money.zero,
    ),
    'cancelled': PaymentCancelled(),
    'failed': PaymentFailed(message: 'x', code: 'payment_declined'),
  }.entries) {
    testWidgets('server ${entry.key} pops the page', (tester) async {
      await pumpPushedPage(tester);
      expect(find.text('instapay@merchant'), findsOneWidget);

      stub.watchController.add(entry.value);
      await tester.pumpAndSettle();

      expect(find.byType(InstapayInstructionsPage), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });
  }
}
