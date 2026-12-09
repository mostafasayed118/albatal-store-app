import '../../core/entities/money.dart';

/// Typed navigation payload for the payment-method route (P1-08).
///
/// Replaces the former untyped `Map<String, dynamic>` extra whose
/// `total`/`orderId`/`customerEmail` keys were stringly-typed casts at
/// the receiving page. Only these three values are consumed by the
/// payment-method page; the checkout producer previously also stuffed
/// subtotal/shipping/address into the map, which nothing read.
final class PaymentMethodArgs {
  const PaymentMethodArgs({
    required this.orderId,
    required this.total,
    required this.customerEmail,
  });

  /// Canonical server order id created before payment initiation.
  final String orderId;

  /// Server-validated order total shown and charged on the payment page.
  final Money total;

  /// Signed-in customer email handed to the card provider. Empty (never
  /// a fake fallback) blocks payment on the receiving page.
  final String customerEmail;
}

/// Typed navigation payload for the InstaPay instructions route (P1-08).
///
/// Carries ids only — never a live cubit. The instructions page builds
/// its own `PaymentCubit` from the composition-root `PaymentService`
/// and resumes the server session by order id (the `instapay-initiate`
/// edge function is idempotent per order), so no bloc instance crosses
/// the route boundary anymore.
final class InstapayInstructionsArgs {
  const InstapayInstructionsArgs({
    required this.orderId,
    required this.total,
  });

  /// Canonical server order id whose pending InstaPay payment resumes.
  final String orderId;

  /// Order total the page's owned cubit is initialized with. The
  /// transfer amount actually displayed always comes from the server
  /// (`InstapayInstructions.amount`), never from this value.
  final Money total;
}

/// Pop result returned by the InstaPay instructions page (P1-08).
///
/// The page owns its cubit, so failures that happen only inside the
/// page (e.g. a rejected proof upload) are invisible to the parent
/// page's cubit — which is still watching the ORDER server-side. The
/// parent uses [errorCode] to surface a page-local failure after the
/// pop; server-terminal outcomes need no result because the parent's
/// own status watch observes them exactly as before.
final class InstapayInstructionsOutcome {
  const InstapayInstructionsOutcome({this.errorCode});

  /// Machine-readable failure code when the page ended on a title-local
  /// failure, or null for any other exit (back-out, terminal status,
  /// success).
  final String? errorCode;
}
