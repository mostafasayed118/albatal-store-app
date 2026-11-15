import 'dart:async';

import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_hydration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restore waits for the catalog load to finish', () async {
    final catalog = Completer<void>();
    var restored = false;

    final future = restoreCartAfterCatalog(
      catalogLoad: catalog.future,
      restoreCart: () async => restored = true,
    );

    await Future<void>.delayed(Duration.zero);
    expect(restored, isFalse, reason: 'cart must not hydrate on a cold cache');

    catalog.complete();
    await future;
    expect(restored, isTrue);
  });

  test('restore still runs when the catalog load throws', () async {
    var restored = false;
    final future = restoreCartAfterCatalog(
      catalogLoad: Future<void>.error(StateError('offline')),
      restoreCart: () async => restored = true,
    );
    await future;
    expect(restored, isTrue);
  });

  test('restore runs after the catalog timeout', () async {
    var restored = false;
    await restoreCartAfterCatalog(
      catalogLoad: Completer<void>().future,
      timeout: const Duration(milliseconds: 10),
      restoreCart: () async => restored = true,
    );
    expect(restored, isTrue);
  });
}
