import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/features/payments/domain/entities/payment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('unified payment failure carrier (P2-29)', () {
    test('PaymentFailed exposes the shared AppError carrier', () {
      const failed = PaymentFailed(message: 'declined', code: 'card_declined');

      expect(failed.error, isA<AppError>());
      expect(failed.error.message, 'declined');
      expect(failed.error.code, 'card_declined');
      // Legacy getters stay in sync with the carrier.
      expect(failed.message, failed.error.message);
      expect(failed.code, failed.error.code);
    });

    test('InstapayUnavailable exposes the same carrier shape', () {
      const unavailable = InstapayUnavailable(
        message: 'not configured',
        code: 'instapay_unconfigured',
      );

      expect(unavailable.error, isA<AppError>());
      expect(unavailable.error.message, 'not configured');
      expect(unavailable.error.code, 'instapay_unconfigured');
      expect(unavailable.message, unavailable.error.message);
      expect(unavailable.code, unavailable.error.code);
    });

    test('a codeless failure carries a null code', () {
      const failed = PaymentFailed(message: 'stub');

      expect(failed.error.message, 'stub');
      expect(failed.error.code, isNull);
    });
  });
}
