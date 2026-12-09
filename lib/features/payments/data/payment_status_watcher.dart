import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/entities/money.dart';
import '../../../core/utils/safe_parse.dart';
import '../../../shared/services/logger.dart';
import '../../../shared/utils/app_durations.dart';
import '../domain/entities/payment.dart';

/// Watches the `payments` row for an order via Supabase Realtime.
///
/// Extracted from [PaymobPaymentService] so the realtime + fallback-poll
/// machinery lives in one place. Same emissions, same timing, same
/// payloads — the service delegates to this watcher.
final class PaymentStatusWatcher {
  PaymentStatusWatcher({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  /// Monotonic sequence giving every [watch] call its own Realtime
  /// channel name. P1-08: two cubits can now watch the same order at
  /// once (the payment-method page's cubit and the instructions page's
  /// owned cubit), and supabase_flutter deduplicates channels by name —
  /// identical names would collapse the two subscriptions into one.
  static int _channelSeq = 0;

  /// Maps a `payments` row to its terminal [PaymentResult].
  ///
  /// Single shared mapping for BOTH the realtime callback and the 45s
  /// fallback poll in [watch] — identical rows always yield
  /// identical payloads. Returns null for non-terminal rows
  /// (`pending`/unknown/missing status) so both callers keep polling.
  /// Payloads are byte-identical to the pre-refactor inline branches
  /// (no `code` on the gateway-decline failure — codes unchanged).
  /// [PaymentSuccess.amount] is intentionally always [Money.zero]: the
  /// order total is server-authoritative and already persisted on the
  /// order row, so the watcher never re-states an amount (same
  /// placeholder convention as [PaymobPaymentService]'s login-only
  /// success paths).
  /// `cancelled`/`expired` (and `canceled`) map to [PaymentCancelled] so
  /// the cubit ends its wait instead of polling until the 15min timeout.
  /// Server status aliases that all mean "the customer cannot pay this
  /// order anymore". Kept in one place so a new alias is one edit.
  static const Set<String> _cancelledStatuses = {
    'cancelled',
    'canceled',
    'expired',
  };

  static PaymentResult? terminalResultForRow(Map<String, dynamic> row) {
    final status = safeString(row, 'status').toLowerCase();
    if (status == 'success') {
      return PaymentSuccess(
        transactionId: safeString(row, 'transaction_id'),
        amount: Money.zero,
      );
    }
    if (status == 'failed') {
      return const PaymentFailed(
        message: 'Payment was declined by the gateway',
        code: 'payment_declined',
      );
    }
    if (_cancelledStatuses.contains(status)) {
      return const PaymentCancelled();
    }
    return null;
  }

  /// Subscribe to the `payments` row for [orderId] via Supabase Realtime.
  ///
  /// The `/paymob-callback` webhook updates the row server-side; this
  /// stream observes those updates and emits a terminal [PaymentResult]
  /// when `status` becomes `success` or `failed`. The returned stream
  /// is single-subscription — the cubit owns its subscription and
  /// cancels it on terminal status or [close]. Cancelling the
  /// subscription also unsubscribes the Realtime channel so we don't
  /// leak DB listeners.
  Stream<PaymentResult> watch(String orderId) {
    final controller = StreamController<PaymentResult>();
    RealtimeChannel? channel;
    Timer? fallbackTimer;
    final completer = Completer<void>();
    bool hasEmitted = false;

    // Single shared terminal-emission path for the realtime callback
    // and the fallback poll below: exactly-once add, cancels the
    // fallback timer, completes the `done` completer.
    void emitTerminal(PaymentResult result) {
      if (completer.isCompleted || controller.isClosed || hasEmitted) return;
      hasEmitted = true;
      if (!completer.isCompleted) completer.complete();
      fallbackTimer?.cancel();
      controller.add(result);
    }

    controller.onListen = () {
      channel = _client
          .channel('payment-$orderId-${++_channelSeq}')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'payments',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'order_id',
              value: orderId,
            ),
            callback: (payload) {
              if (completer.isCompleted) return;
              final result =
                  PaymentStatusWatcher.terminalResultForRow(payload.newRecord);
              if (result != null) emitTerminal(result);
              // Other status values (e.g. 'pending') are ignored — the
              // webhook will update the row again when terminal.
            },
          )
          .subscribe();

      // Periodic fallback poll (was one-shot). Supabase Realtime
      // postgres_changes delivery was observed silently broken on
      // staging (subscriptions accepted, realtime.subscription never
      // populated, zero events — see
      // docs/evidence/ffaa420/STAGING_E2E_INSTAPAY.md). A single
      // 45s poll cannot cover InstaPay, where admin approval happens
      // at an arbitrary later time, so keep polling until a terminal
      // status is observed. The 15-minute watch timeout in
      // PaymentCubit still bounds the total wait; cancelling the
      // subscription (onListen/onCancel) cancels this timer. The
      // in-flight guard prevents overlapping polls if a poll is
      // slower than the interval.
      var pollInFlight = false;
      fallbackTimer =
          Timer.periodic(AppDurations.paymentPollInterval, (_) async {
        if (pollInFlight ||
            completer.isCompleted ||
            controller.isClosed ||
            hasEmitted) {
          return;
        }
        pollInFlight = true;
        try {
          // `order_id` is not globally unique (a failed attempt plus an
          // active retry leaves two rows), so a bare maybeSingle() throws
          // on multi-row results and the poll never resolves. Pick the
          // newest row deterministically instead.
          final row = await _client
              .from('payments')
              .select('status, transaction_id')
              .eq('order_id', orderId)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          if (completer.isCompleted || controller.isClosed || hasEmitted) {
            return;
          }
          if (row == null) return; // keep polling — nothing yet
          final result = PaymentStatusWatcher.terminalResultForRow(row);
          if (result != null) emitTerminal(result);
          // Other statuses (e.g. 'pending') keep the poll running.
        } catch (e) {
          Log.w('Payment status fallback poll failed.',
              error: e, category: LogCategory.payment);
        } finally {
          pollInFlight = false;
        }
      });
    };

    controller.onCancel = () {
      fallbackTimer?.cancel();
      // Unsubscribe AND remove: unsubscribe() only detaches the socket
      // subscription, while the channel stays registered on the client's
      // internal list — a per-order watcher used repeatedly would
      // accumulate stale channel entries (v5 audit minor). removeChannel
      // also unsubscribes if needed, so it alone is sufficient.
      if (channel != null) {
        unawaited(_client.removeChannel(channel!));
        channel = null;
      }
      // Release the controller itself: single-subscription by contract, so
      // after the cubit cancels, nobody can listen again. Closing here
      // (guarded) makes the teardown deterministic instead of waiting for
      // GC, and emitTerminal's isClosed guard already tolerates it.
      if (!controller.isClosed) unawaited(controller.close());
    };

    return controller.stream;
  }
}
