import 'package:al_batal_elite/features/storefront/presentation/pages/orders_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('order lifecycle: cancel and tracking copy', (tester) async {
    // Step 1 — sign in; My Orders only appears on the authenticated profile.
    await pumpRealApp(tester);
    await signInThroughUi(tester);
    await tester.tap(find.text('My Orders').first);
    await tester.pumpAndSettle();
    expect(find.byType(OrdersPage), findsOneWidget);

    // Step 2 — expand the pending order and cancel it with confirmation.
    await tester.tap(find.text('#ORD-PENDING').first);
    await tester.pumpAndSettle();
    final cancel = find.text('Cancel Order');
    expect(cancel, findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.text('Cancel this order?'), findsOneWidget);
    await tester.tap(find.text('Yes, cancel order'));
    await tester.pumpAndSettle();

    // Step 3 — the server result (fake repo) moves the row to Cancelled.
    expect(find.text('Cancelled'), findsWidgets);

    // Step 4 — a shipped order exposes carrier + tracking with copy.
    // ListView.builder reuses the first card's expanded state after the
    // cancelled row is removed, so expand only when it is still collapsed.
    if (find.textContaining('Aramex').evaluate().isEmpty) {
      await tester.tap(find.text('#ORD-SHIPPED').first);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Aramex'), findsWidgets);
    expect(find.textContaining('AWB-123'), findsWidgets);
    final copy = find.byTooltip('Copy');
    expect(copy, findsOneWidget);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('Tracking number copied'), findsOneWidget);
  });
}
