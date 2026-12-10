import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/components/step_indicator.dart';
import '../../../../shared/components/stitch/stitch_primary_cta.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../../../shared/routing/payment_route_args.dart';
// P2-30: deep import — the storefront barrel is domain-only (no CartCubit).
import '../../../storefront/presentation/cubit/cart_cubit.dart';
import '../../domain/entities/payment.dart';
import '../../domain/paymob_url_guard.dart';
import '../../domain/repositories/payment_service.dart';
import '../cubit/payment_cubit.dart';
import '../payment_error_mapper.dart';
import '../widgets/payment_option.dart';

/// Payment method selection page.
///
/// SECURITY NOTE: on payment success this page navigates to
/// the order-success screen and clears the local cart. It
/// does NOT call `OrdersCubit.place()` — the canonical order
/// was already created server-side by the `create_checkout_order`
/// RPC before payment initiation, and the customer's order
/// history is read from the server, not from a local
/// SharedPreferences duplicate.
class PaymentMethodPage extends StatefulWidget {
  const PaymentMethodPage({
    super.key,
    required this.args,
    this.paymentCubit,
    this.paymentService,
  }) : assert(
          paymentCubit != null || paymentService != null,
          'PaymentService must be injected at the composition root '
          '(audit 2026-09-13: the page no longer service-locates).',
        );

  /// Typed route payload (P1-08): order id + server total + customer
  /// email, replacing the former untyped extra map.
  final PaymentMethodArgs args;

  /// Optional injected cubit — used by widget tests to drive
  /// deterministic state transitions. When null (production),
  /// the page creates its own cubit from [paymentService],
  /// which the router resolves at the composition root. This
  /// mirrors the optional-dependency convention of [CheckoutPage].
  final PaymentCubit? paymentCubit;

  /// [PaymentService] resolved at the composition root (audit
  /// 2026-09-13: no GetIt fallback in the page). Ignored when
  /// [paymentCubit] is provided.
  final PaymentService? paymentService;

  @override
  State<PaymentMethodPage> createState() => _PaymentMethodPageState();
}

class _PaymentMethodPageState extends State<PaymentMethodPage> {
  bool _checkoutOpened = false;
  bool _successNavigated = false;
  bool _instructionsOpened = false;

  /// Opens the hosted checkout and re-arms the attempt if the user comes
  /// back without a terminal server result. Without this, the state stays
  /// [PaymentStatus.awaitingVerification] forever while the Pay button is
  /// enabled but [PaymentCubit.processPayment] silently returns — a dead
  /// end. Terminal results are left alone (the listener owns those).
  Future<void> _openCheckout(
    BuildContext routeContext,
    PaymentCubit cubit,
    String checkoutUrl,
  ) async {
    await routeContext.push(Routes.paymobCheckout, extra: checkoutUrl);
    if (!mounted) return;
    _checkoutOpened = false;
    _instructionsOpened = false;
    cubit.rearmAbandonedAttempt();
  }

  /// Same contract as [_openCheckout] for the InstaPay instructions route.
  ///
  /// P1-08: only typed ids cross the route boundary — the instructions
  /// page builds its own cubit and resumes the (idempotent) server
  /// session. This page's cubit keeps its own server-status watch while
  /// the instructions route is on top, so terminal outcomes still land
  /// here through the listener below. The pop outcome only carries
  /// page-local failures (e.g. a rejected proof upload) that this
  /// page's watcher cannot observe.
  Future<void> _openInstructions(
    BuildContext routeContext,
    PaymentCubit cubit,
    String orderId,
  ) async {
    final l = routeContext.l10n;
    final messenger = ScaffoldMessenger.of(routeContext);
    final outcome = await routeContext.push<InstapayInstructionsOutcome>(
      Routes.instapayInstructions,
      extra: InstapayInstructionsArgs(
        orderId: orderId,
        total: widget.args.total,
      ),
    );
    if (!mounted) return;
    _checkoutOpened = false;
    _instructionsOpened = false;
    final errorCode = outcome?.errorCode;
    if (errorCode != null &&
        cubit.state.status == PaymentStatus.awaitingProof) {
      // Page-local failure: the shared server row is still pending, so
      // only the instructions page saw it. Surface it here, then re-arm
      // below keeps the retry immediate.
      messenger.showSnackBar(SnackBar(
        content:
            Text(paymentMessageForCode(l, errorCode, l.paymentFailedRetry)),
      ));
    }
    cubit.rearmAbandonedAttempt();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final total = widget.args.total;
    final orderId = widget.args.orderId.trim();
    // No fake fallback: an empty email blocks below with a clear error
    // instead of silently sending an unreachable address to the provider.
    final customerEmail = widget.args.customerEmail.trim();

    // Production: create a PaymentCubit from the registered
    // [PaymentService] (or an injected [paymentService]) and
    // initialize it for this order. Tests: inject a preconfigured
    // cubit via [widget.paymentCubit] so they can drive state
    // transitions deterministically — the page must not shadow
    // it with its own GetIt lookup.
    final consumer = BlocConsumer<PaymentCubit, PaymentState>(
      listenWhen: (previous, current) =>
          previous.status != current.status ||
          previous.checkoutUrl != current.checkoutUrl,
      listener: (context, state) {
        final l = context.l10n;
        // A new attempt begins — re-arm the route-open guards so a
        // retry (or a return via back-navigation) can re-open them.
        if (state.status == PaymentStatus.processing) {
          _instructionsOpened = false;
        }
        if (state.status == PaymentStatus.awaitingVerification &&
            !_checkoutOpened) {
          final checkoutUrl = state.checkoutUrl;
          if (checkoutUrl == null ||
              !PaymobUrlGuard.isSafePaymobCheckoutUrl(checkoutUrl)) {
            context.read<PaymentCubit>().cancel();
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(l.paymentLinkInvalid),
            ));
            return;
          }
          _checkoutOpened = true;
          unawaited(_openCheckout(
              context, context.read<PaymentCubit>(), checkoutUrl));
        } else if (state.status == PaymentStatus.awaitingProof &&
            !_instructionsOpened) {
          // InstaPay (041): open the instructions route with typed ids
          // only (P1-08). The page owns its cubit and resumes the server
          // session by order id; this page's cubit keeps watching the
          // same order, so terminal messaging below is unchanged. The
          // cubit's session order id is authoritative (in production it
          // equals the args order id it was initialized with).
          _instructionsOpened = true;
          unawaited(_openInstructions(
              context, context.read<PaymentCubit>(), state.orderId));
        } else if (state.status == PaymentStatus.success &&
            !_successNavigated) {
          final successOrderId = state.orderId.trim();
          if (successOrderId.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(l.paymentSucceededNoReference),
            ));
            return;
          }
          _successNavigated = true;
          // Clear the local cart only. The canonical order
          // lives on the server; order history is fetched
          // from there, not duplicated locally.
          context.read<CartCubit>().clear();
          context.go(Routes.orderSuccess, extra: successOrderId);
        } else if (state.status == PaymentStatus.failed ||
            state.status == PaymentStatus.cancelled ||
            state.status == PaymentStatus.expired ||
            state.status == PaymentStatus.timedOut) {
          // Pop the hosted-checkout WebView if it is still on top so
          // the user lands back on this page and can read the
          // recoverable error + retry. Only pop when we actually
          // opened the checkout, so a failure that happens before
          // navigation (e.g. initiation error) does not pop an
          // unrelated route.
          final checkoutWasOpen = _checkoutOpened;
          _checkoutOpened = false;
          _instructionsOpened = false;
          if (checkoutWasOpen && context.canPop()) context.pop();
          // The fallback is localized copy, never the raw message: a codeless
          // failure carries app- or server-authored English, and this snackbar
          // is a shopper-facing surface (audit 2026-09-19, sweep part 32).
          final message = paymentMessageForCode(
            l,
            state.errorMessage,
            switch (state.status) {
              PaymentStatus.cancelled => l.paymentCancelledRetry,
              PaymentStatus.expired => l.paymentExpiredRetry,
              PaymentStatus.timedOut => l.paymentTimedOutRetry,
              _ => l.paymentFailedRetry,
            },
          );
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      },
      builder: (context, state) {
        if (orderId.isEmpty || customerEmail.isEmpty) {
          return ResponsiveScaffold(
            appBar: AppBar(title: Text(l.selectPaymentMethod)),
            body: Center(
              child: Text(orderId.isEmpty
                  ? l.orderReferenceMissing
                  : l.customerEmailMissing),
            ),
          );
        }
        return ResponsiveScaffold(
          appBar: AppBar(title: Text(l.selectPaymentMethod)),
          body: ListView(
            padding: const EdgeInsetsDirectional.all(16),
            children: [
              // Continuity with checkout's stepper: payment is stage 2 of
              // Address → Payment → Review (Stitch "Checkout (Updated)").
              StepIndicator(
                steps: [l.shippingAddress, l.payment, l.reviewOrder],
                currentStep: 1,
                scheme: scheme,
              ),
              const SizedBox(height: 24),
              Text(l.selectPaymentMethod,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('${l.total}: ${moneyText(l, state.amount)}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold, color: scheme.primary)),
              const SizedBox(height: 24),
              PaymentOption(
                icon: Icons.credit_card,
                title: l.payWithCard,
                subtitle: l.payWithCardDescription,
                isSelected: state.selectedMethod == PaymentMethod.paymobCard,
                onTap: () => context
                    .read<PaymentCubit>()
                    .selectMethod(PaymentMethod.paymobCard),
              ),
              const SizedBox(height: 12),
              PaymentOption(
                icon: Icons.money,
                title: l.cashOnDelivery,
                subtitle: l.cashOnDeliveryDescription,
                isSelected:
                    state.selectedMethod == PaymentMethod.cashOnDelivery,
                onTap: () => context
                    .read<PaymentCubit>()
                    .selectMethod(PaymentMethod.cashOnDelivery),
              ),
              const SizedBox(height: 12),
              PaymentOption(
                icon: Icons.currency_exchange,
                title: l.instapay,
                subtitle: l.instapayDescription,
                isSelected: state.selectedMethod == PaymentMethod.instapay,
                onTap: () => context
                    .read<PaymentCubit>()
                    .selectMethod(PaymentMethod.instapay),
              ),
              const SizedBox(height: 32),
              BlocBuilder<PaymentCubit, PaymentState>(
                builder: (context, state) {
                  return StitchPrimaryCta(
                    label: l.payNow,
                    loading: state.status == PaymentStatus.processing,
                    onPressed: state.canProceed &&
                            state.status != PaymentStatus.processing
                        ? () => context.read<PaymentCubit>().processPayment(
                              customerEmail: customerEmail,
                            )
                        : null,
                  );
                },
              ),
            ],
          ),
        );
      },
    );

    if (widget.paymentCubit != null) {
      // Test path: the caller owns the cubit's lifecycle.
      return BlocProvider<PaymentCubit>.value(
        value: widget.paymentCubit!,
        child: consumer,
      );
    }
    // Production path: BlocProvider owns and disposes the cubit.
    return BlocProvider<PaymentCubit>(
      create: (_) => PaymentCubit(
        widget.paymentService!,
      )..initPayment(
          amount: total,
          orderId: orderId,
        ),
      child: consumer,
    );
  }
}
