import 'package:al_batal_elite/features/auth/presentation/pages/sign_up_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sign-in validator (full-check P2-49)', () {
    test('short legacy password is accepted at sign-in', () {
      expect(signInPasswordValidator('abc'), isNull);
      expect(signInPasswordValidator('1234567'), isNull);
    });

    test('empty password is rejected with the required message', () {
      expect(
        signInPasswordValidator('', requiredMessage: 'Required'),
        'Required',
      );
      expect(signInPasswordValidator(null, requiredMessage: 'Required'),
          'Required');
    });
  });

  group('reset strength matches sign-up (full-check P2-49)', () {
    test('digits-only 8-char password is weak for new passwords', () {
      expect(
        signUpPasswordValidator('12345678', tooWeakMessage: 'Weak'),
        'Weak',
      );
    });
  });
}
