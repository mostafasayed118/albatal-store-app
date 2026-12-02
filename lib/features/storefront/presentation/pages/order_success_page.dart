import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../generated/l10n/app_localizations.dart';
import '../../../../shared/components/app_button.dart';
import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/components/scrollable_center.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/services/notification_service.dart';
import '../cubit/orders_cubit.dart';
import '../widgets/success_burst.dart';

class OrderSuccessPage extends StatefulWidget {
  const OrderSuccessPage(
      {super.key, required this.orderId, this.notificationService, this.order});
  final String orderId;

  /// Optional order snapshot. When supplied, the confirmation renders the
  /// delivery, address, summary and payment-method blocks from this data.
  /// Never synthesized from guesses.
  final Order? order;

  /// §12: local order confirmation, resolved at the composition root.
  /// Null (pre-DI widget tests) degrades to [NoOpNotificationService].
  final NotificationService? notificationService;

  @override
  State<OrderSuccessPage> createState() => _OrderSuccessPageState();
}

final class _OrderSuccessPageState extends State<OrderSuccessPage> {
  @override
  void initState() {
    super.initState();
    // §12: local order confirmation. The service itself is gated by the
    // user's notification opt-in and fails silently when unavailable.
    final notifications =
        widget.notificationService ?? const NoOpNotificationService();
    notifications.showOrderNotification(
      title: 'Al Batal Elite',
      body: 'Order #${widget.orderId} confirmed',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final id = widget.orderId.trim();
    final order = widget.order ?? _findOrder(context, id);
    if (id.isEmpty) {
      return ResponsiveScaffold(
        body: ScrollableCenter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 60, color: scheme.error),
              const SizedBox(height: 16),
              Text(
                // Localized (was a hardcoded English string) and says
                // what to do next: check the order history.
                l.orderReferenceMissing,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
              StitchPrimaryCta(
                label: l.trackMyOrder,
                onPressed: () => context.go(Routes.orders),
              ),
            ],
          ),
        ),
      );
    }
    // One physical tick at the finish line — the only moment a purchase
    // app should physically congratulate the user. [_SuccessBurst] fires
    // it once on entry and plays the check-mark pop.
    return ResponsiveScaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsetsDirectional.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SuccessBurst(),
              const SizedBox(height: 24),
              Text(l.successTitle,
                  style: Theme.of(context).textTheme.headlineLarge),
              const SizedBox(height: 8),
              Text(l.orderPlacedBody, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text('#$id',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: scheme.primary)),
              if (order != null) ...[
                const SizedBox(height: 24),
                _OrderInfoBlocks(order: order, l: l, scheme: scheme),
              ],
              const SizedBox(height: 32),
              StitchPrimaryCta(
                label: l.trackMyOrder,
                onPressed: () => context.go(Routes.orders),
              ),
              const SizedBox(height: 8),
              AppButton(
                label: l.continueShopping,
                style: AppButtonStyle.outline,
                onPressed: () => context.go(Routes.home),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Resolves the already-placed order from the app-scoped order book when
  /// the caller passed only an id. Read-only: no order or payment is created.
  Order? _findOrder(BuildContext context, String id) {
    try {
      for (final order in context.read<OrdersCubit>().state.orders) {
        if (order.id == id) return order;
      }
    } catch (_) {
      // No order book in this harness: the id-only view stays as before.
    }
    return null;
  }
}

/// Confirmation blocks drawn from the placed order only. Missing fields are
/// omitted rather than invented; no totals are recomputed here.
final class _OrderInfoBlocks extends StatelessWidget {
  const _OrderInfoBlocks({
    required this.order,
    required this.l,
    required this.scheme,
  });

  final Order order;
  final AppLocalizations l;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final address = order.address;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _block(l.shipping, [
          if (order.carrier != null) _row(l.carrier, order.carrier!),
          if (order.trackingNumber != null)
            _row(l.trackingNumber, order.trackingNumber!),
        ]),
        const SizedBox(height: 12),
        _block(l.shippingTo, [
          Text(
            address == null
                ? l.noAddressProvided
                : '${address.line}, ${address.city}, ${address.country}',
          ),
        ]),
        const SizedBox(height: 12),
        _block(l.orderSummary, [
          _row(l.subtotal, moneyText(l, order.subtotal)),
          _row(l.shipping, moneyText(l, order.shipping)),
          _row(l.total, moneyText(l, order.total)),
        ]),
        const SizedBox(height: 12),
        _block(l.paymentMethod, [
          _row(
            l.paid,
            order.paymentMethod.isEmpty
                ? l.paymentMethodUnknown
                : order.paymentMethod,
          ),
        ]),
      ],
    );
  }

  Widget _block(String title, List<Widget> rows) => AppCard(
        child: Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(color: scheme.primary)),
              const SizedBox(height: 8),
              ...rows,
            ],
          ),
        ),
      );

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(value),
          ],
        ),
      );
}
