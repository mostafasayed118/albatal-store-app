import 'package:al_batal_elite/core/utils/phone_validator.dart';
import 'package:flutter_test/flutter_test.dart';

/// P2-58: the validator has no built-in English fallback message; every
/// caller supplies its localized copy, so the helper always passes one.
String? _v(String? input) =>
    phoneValidator(input, invalidMessage: 'invalid phone');

void main() {
  group('phoneValidator', () {
    test('accepts the canonical 11-digit local form', () {
      expect(_v('01012345678'), isNull);
    });

    test('accepts every allocated Egyptian mobile prefix', () {
      expect(_v('01012345678'), isNull); // Orange
      expect(_v('01112345678'), isNull); // Vodafone
      expect(_v('01212345678'), isNull); // Etisalat
      expect(_v('01512345678'), isNull); // WE
    });

    test('accepts the 10-digit national form without the leading zero', () {
      expect(_v('1012345678'), isNull);
    });

    test('accepts the Egypt country code in its three spellings', () {
      expect(_v('+201012345678'), isNull);
      expect(_v('00201012345678'), isNull);
      expect(_v('201012345678'), isNull);
      // Country code followed by the zeroed national form also resolves.
      expect(_v('+2001012345678'), isNull);
    });

    test('accepts the separators people actually type', () {
      expect(_v('010 1234 5678'), isNull);
      expect(_v('010-1234-5678'), isNull);
      expect(_v('(010) 1234 5678'), isNull);
      expect(_v(' 01012345678 '), isNull);
      expect(_v('+20 101 234 5678'), isNull);
    });

    test('rejects non-mobile prefixes (unallocated and landline)', () {
      // 013/014 are not allocated to Egyptian mobile operators.
      expect(_v('01312345678'), isNotNull);
      expect(_v('01412345678'), isNotNull);
      // Cairo landline shape.
      expect(_v('0223333333'), isNotNull);
    });

    test('rejects wrong digit counts', () {
      expect(_v('0101234567'), isNotNull); // one digit short
      expect(_v('010123456789'), isNotNull); // one digit long
      expect(_v('101234567'), isNotNull); // 9 national digits
    });

    test('rejects letters, symbols and empty input', () {
      expect(_v('call me'), isNotNull);
      expect(_v('01012345678x'), isNotNull);
      expect(_v(''), isNotNull);
      expect(_v('   '), isNotNull);
      expect(_v(null), isNotNull);
    });

    test('returns the passed localized message on failure', () {
      expect(
        phoneValidator('nope', invalidMessage: 'رقم غير صالح'),
        'رقم غير صالح',
      );
    });

    test('returns null when valid, same contract as emailValidator', () {
      expect(phoneValidator('01112345678', invalidMessage: 'x'), isNull);
    });
  });
}
