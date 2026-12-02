import 'package:al_batal_elite/features/storefront/presentation/pages/order_success_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/experience_harnesses.dart';

void main() {
  group('Stitch phase-2 screen CTAs', () {
    testWidgets(
        '20 Order Success uses the gold Stitch track CTA and keeps '
        'the secondary shopping action', (tester) async {
      await tester.pumpWidget(
        experienceApp(const OrderSuccessPage(orderId: 'AB-92837')),
      );
      await tester.pumpAndSettle();

      final cta = find.byKey(const ValueKey('stitchPrimaryCta'));
      expect(cta, findsOneWidget);
      expect(
        find.descendant(of: cta, matching: find.text('Track My Order')),
        findsOneWidget,
      );
      expect(find.text('Continue Shopping'), findsOneWidget);
      expect(find.text('#AB-92837'), findsOneWidget);
    });

    testWidgets('20 Order Success missing reference keeps its recovery CTA',
        (tester) async {
      await tester.pumpWidget(
        experienceApp(const OrderSuccessPage(orderId: '')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('stitchPrimaryCta')), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });
  });
}
