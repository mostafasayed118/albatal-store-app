import 'package:al_batal_elite/shared/components/stitch/stitch_primary_cta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('StitchPrimaryCta renders the gold gradient, label and arrow',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StitchPrimaryCta(
          label: 'Sign In',
          onPressed: () => taps++,
        ),
      ),
    ));

    final box = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('stitchPrimaryCta')),
    );
    expect(box.decoration, isA<BoxDecoration>());
    expect((box.decoration as BoxDecoration).gradient, isA<LinearGradient>());
    expect(find.widgetWithText(FilledButton, 'Sign In'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    expect(taps, 1);
  });

  testWidgets('StitchPrimaryCta shows a spinner and disables while loading',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StitchPrimaryCta(
          label: 'Sign In',
          loading: true,
          showArrow: false,
          onPressed: () => taps++,
        ),
      ),
    ));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsNothing);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.tap(find.byType(FilledButton));
    expect(taps, 0);
  });
}
