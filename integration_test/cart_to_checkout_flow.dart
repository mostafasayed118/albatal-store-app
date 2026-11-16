import 'package:al_batal_elite/core/entities/address.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/checkout_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/checkout_page.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/order_success_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cart to checkout: metered cut, quantity, fake COD success',
      (tester) async {
    // Step 1 — launch with a deliverable address and open the metered
    // product through Categories.
    await pumpRealApp(tester, addresses: const [
      Address(
        id: 'addr-1',
        recipient: 'Mona',
        line: '12 Talaat Harb St',
        city: 'Cairo',
        country: 'Egypt',
        phone: '01012345678',
        isDefault: true,
      ),
    ]);

    // Checkout is an auth-gated route: sign in before building the cart.
    await signInThroughUi(tester);

    await tapNav(tester, 'Categories');
    await tester.tap(find.text('Cotton').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Golden Cotton Weave').first);
    await tester.pumpAndSettle();

    // Step 2 — choose a metered cut and add it successfully.
    final cutControls = find.byTooltip('Cut length');
    if (cutControls.evaluate().isNotEmpty) {
      await tester.tap(cutControls.last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.textContaining('Add to Cart').first);
    await tester.pumpAndSettle();

    // Step 3 — product detail is a top-level route; go back to the shell,
    // open the cart, change the quantity, then proceed to checkout.
    await backToShell(tester);
    await tapNav(tester, 'Cart');
    expect(find.textContaining('Golden Cotton Weave'), findsWidgets);
    final increment = find.byIcon(Icons.add);
    if (increment.evaluate().isNotEmpty) {
      await tester.tap(increment.first);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Proceed to Checkout'));
    await tester.pumpAndSettle();

    // Step 4 — select the seeded address deterministically (the UI's
    // address listener is async and may not have fired yet), then create
    // the pending order. A resumed payable order shows "Complete Payment".
    expect(find.byType(CheckoutPage), findsOneWidget);
    // CheckoutPage creates the BlocProvider inside its own subtree, so read
    // from a descendant (the CTA) rather than the page element itself.
    final checkoutContext = tester.element(find.text('Proceed to Payment'));
    checkoutContext.read<CheckoutCubit>().selectAddress(
          const Address(
            id: 'addr-1',
            recipient: 'Mona',
            line: '12 Talaat Harb St',
            city: 'Cairo',
            country: 'Egypt',
            phone: '01012345678',
            isDefault: true,
          ),
        );
    await tester.pumpAndSettle();
    final resume = find.text('Complete Payment');
    final proceed = find.text('Proceed to Payment');
    if (resume.evaluate().isNotEmpty) {
      await tester.tap(resume);
    } else {
      expect(proceed, findsOneWidget);
      await tester.tap(proceed);
    }
    await tester.pumpAndSettle();

    // Step 5 — pay with the fake COD gateway and reach the receipt.
    final cod = find.text('Cash on Delivery');
    if (cod.evaluate().isNotEmpty) {
      await tester.tap(cod.first);
      await tester.pumpAndSettle();
    }
    final pay = find.text('Pay Now');
    if (pay.evaluate().isNotEmpty) {
      await tester.tap(pay.first);
      await tester.pumpAndSettle();
    }

    expect(find.byType(OrderSuccessPage), findsOneWidget,
        reason: 'fake COD gateway must reach order success');
  });
}
