import 'package:al_batal_elite/features/payments/data/paymob_failures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('oversized proof is rejected before upload (full-check P2-54)', () {
    final oversized = List<int>.filled(5 * 1024 * 1024 + 1, 7);
    final failure = validateInstapayProof(proofBytes: oversized, ext: 'png');
    expect(failure, isNotNull);
    expect(failure!.code, 'proof_too_large');
  });

  test('proof at exactly the cap still passes', () {
    final atCap = List<int>.filled(5 * 1024 * 1024, 7);
    expect(validateInstapayProof(proofBytes: atCap, ext: 'jpg'), isNull);
  });
}
