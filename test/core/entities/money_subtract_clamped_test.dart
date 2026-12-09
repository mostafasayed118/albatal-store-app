import 'package:al_batal_elite/core/entities/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('subtractClamped floors at zero when discount exceeds total', () {
    expect(const Money(1000).subtractClamped(const Money(1500)), Money.zero);
    expect(
        const Money(1000).subtractClamped(const Money(400)), const Money(600));
    expect(const Money(1000) - const Money(400), const Money(600));
  });

  // P2-42: the non-negative invariant must hold in release builds too,
  // where the constructor assert is stripped. Plain subtraction and a
  // negative factor floor at zero instead of minting negative money.
  test('subtraction and negative factors floor at zero (P2-42)', () {
    expect(const Money(1000) - const Money(1500), Money.zero);
    expect(const Money(1000) * -2, Money.zero);
    expect(const Money(1000) * 0, Money.zero);
    expect(const Money(1000) * 3, const Money(3000));
  });
}
