import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Explicit surface sizes used by the responsive sweep.
enum ProbeSurface {
  phonePortrait('phone portrait', Size(390, 844)),
  phoneLandscape('phone landscape', Size(844, 390)),
  tabletPortrait('600dp tablet portrait', Size(600, 960)),
  tabletLandscape('1000dp tablet landscape', Size(1000, 800));

  const ProbeSurface(this.label, this.size);

  final String label;
  final Size size;
}

void setProbeSurface(WidgetTester tester, ProbeSurface surface) {
  tester.view.physicalSize = surface.size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Primary actions may be below the fold; the reviewer must be able to
/// reach them by scrolling rather than being blocked by a stretched layout.
Future<void> expectActionReachable(WidgetTester tester, Finder action) async {
  expect(action, findsWidgets);
  await tester.scrollUntilVisible(
    action.first,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  expect(action, findsWidgets);
}

/// Material's touch-target floor. Applies to the rendered box, so a padded
/// IconButton passes while a bare 24x24 icon does not.
void expectTapTargetsAtLeast48(WidgetTester tester, Finder controls) {
  for (final element in controls.evaluate()) {
    final object = element.renderObject;
    if (object is! RenderBox) continue;
    final size = object.size;
    expect(
      size.width,
      greaterThanOrEqualTo(48),
      reason: 'horizontal touch target must be >= 48dp',
    );
    expect(
      size.height,
      greaterThanOrEqualTo(48),
      reason: 'vertical touch target must be >= 48dp',
    );
  }
}

void expectNoOverflowException(WidgetTester tester) {
  expect(tester.takeException(), isNull,
      reason: 'no overflow/layout exception on this surface');
}
