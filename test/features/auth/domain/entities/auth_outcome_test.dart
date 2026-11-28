import 'package:al_batal_elite/features/auth/domain/entities/auth_outcome.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ConfirmationRequired is an AuthOutcome but not an Authenticated', () {
    final outcome = ConfirmationRequired();
    expect(outcome, isA<AuthOutcome>());
    expect(outcome, isNot(isA<Authenticated>()));
  });
}
