import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/components/step_indicator.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/routing/payment_route_args.dart';
import '../../../../shared/services/image_compressor.dart';
import '../../domain/entities/payment.dart';
import '../../domain/repositories/payment_service.dart';
import '../cubit/payment_cubit.dart';
import '../widgets/instapay_error_body.dart';
import '../widgets/instapay_proof_form.dart';
import '../widgets/instapay_proof_picker.dart';
import '../widgets/instapay_transfer_card.dart';

/// InstaPay transfer instructions + proof submission (migration 041).
///
/// P1-08: the page always owns its [PaymentCubit]. It receives only
/// typed ids ([args]) plus the composition-root [paymentService] —
/// never a live cubit through the route extra — and resumes the server
/// session by re-running initiation for the order: the
/// `instapay-initiate` edge function ensures the single pending
/// InstaPay row and reads it back, so the resume returns the same
/// address/amount instead of creating a duplicate payment. Terminal
/// outcomes pop this page; a page-local failure (proof upload) rides
/// back to the payment-method page as an [InstapayInstructionsOutcome]
/// because the parent's own server watch cannot observe it.
///
/// SECURITY NOTE: the transfer address and amount come from the
/// server ([InstapayInstructions]) — this page never computes or
/// accepts them from the client side. Success is decided ONLY by
/// admin review server-side; the local cubit observes it through the
/// same status stream used for Paymob.
class InstapayInstructionsPage extends StatefulWidget {
  const InstapayInstructionsPage(
      {super.key, this.args, this.paymentService, this.imageCompressor});

  /// Typed route payload: the order id whose pending InstaPay session
  /// resumes here, plus the order total for cubit initialization. Null
  /// (bad deep link) renders the error body.
  final InstapayInstructionsArgs? args;

  /// [PaymentService] the owned cubit is built from, resolved at the
  /// composition root (audit 2026-09-13); tests inject a stub. Null
  /// (deep link without a session) renders the error body.
  final PaymentService? paymentService;

  /// §4 proof-screenshot compression, resolved at the composition root.
  /// Null (pre-DI widget tests) falls back to the raw picker bytes — the
  /// server-side guard still bounds the upload size.
  final ImageCompressor? imageCompressor;

  @override
  State<InstapayInstructionsPage> createState() =>
      _InstapayInstructionsPageState();
}

class _InstapayInstructionsPageState extends State<InstapayInstructionsPage> {
  final _referenceController = TextEditingController();
  final _picker = ImagePicker();
  bool _submitting = false;
  bool _poppedForTerminal = false;
  String? _attachedFileName;
  List<int>? _attachedBytes;
  String? _attachedExt;
  bool _submitted = false;

  /// Page-owned cubit, built from [InstapayInstructionsPage.paymentService]
  /// in [initState]. Null when the route payload or the service is
  /// missing — the body then renders the session-missing error instead
  /// of crashing on a bad deep link.
  PaymentCubit? _cubit;

  @override
  void initState() {
    super.initState();
    final args = widget.args;
    final service = widget.paymentService;
    final orderId = args?.orderId.trim() ?? '';
    if (args == null || service == null || orderId.isEmpty) return;
    final cubit = PaymentCubit(service)
      ..initPayment(amount: args.total, orderId: orderId)
      ..selectMethod(PaymentMethod.instapay);
    _cubit = cubit;
    unawaited(_resume(cubit));
  }

  /// Resume the pending InstaPay session for the order. Initiation is
  /// idempotent server-side (single pending row per order), so this
  /// returns the same instructions the payment-method page already
  /// received — and starts this cubit's own status watch, exactly like
  /// the first initiation did.
  Future<void> _resume(PaymentCubit cubit) async {
    try {
      await cubit.processInstapay();
    } catch (_) {
      // The real service maps every failure to InstapayUnavailable; a
      // throw here (e.g. an unconfigured test fake) must not surface as
      // an unhandled async error — land on the recoverable error body.
      if (!cubit.isClosed) {
        cubit.emitState(cubit.state.copyWith(
          status: PaymentStatus.failed,
          errorMessage: 'payment_start_failed',
        ));
      }
    }
  }

  static const _maxProofBytes = 5 * 1024 * 1024; // mirrors the server guard

  /// Extensions the server allowlist accepts. Client-side pre-check only —
  /// the edge function re-validates (magic-byte check stays server-side).
  static const _allowedProofExtensions = {'png', 'jpg', 'jpeg', 'webp'};

  /// Reference-field bound (mirrors the server column guard).
  static const _maxReferenceLength = 64;

  @override
  void dispose() {
    _referenceController.dispose();
    // This page owns its cubit (P1-08) and closes it with the route;
    // the payment-method page below keeps its own independent cubit.
    final cubit = _cubit;
    _cubit = null;
    if (cubit != null) unawaited(cubit.close());
    super.dispose();
  }

  /// One mounted-guard + snackbar (audit 2026-09-21 LOW: the guard block
  /// was hand-repeated at every message site).
  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickScreenshot() async {
    final l = context.l10n;
    final picked = await pickInstapayProofScreenshot(
      picker: _picker,
      compressor: widget.imageCompressor,
      maxBytes: _maxProofBytes,
      allowedExtensions: _allowedProofExtensions,
      emptyError: l.instapayPickScreenshotError,
      tooLargeError: l.instapayFileTooLarge,
      typeNotAllowedError: l.instapayFileTypeNotAllowed,
      onError: _snack,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _attachedBytes = picked.bytes;
      _attachedExt = picked.ext;
      _attachedFileName = picked.fileName;
    });
  }

  Future<void> _submitProof() async {
    final cubit = _cubit;
    final bytes = _attachedBytes;
    final ext = _attachedExt;
    if (cubit == null || bytes == null || ext == null || _submitting) return;
    final reference = _referenceController.text.trim();
    if (reference.length > _maxReferenceLength) {
      _snack(context.l10n.instapayReferenceTooLong);
      return;
    }
    setState(() => _submitting = true);
    final ok = await cubit.submitInstapayProof(
      proofBytes: bytes,
      fileExt: ext,
      reference: reference,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (ok) {
      setState(() => _submitted = true);
      _snack(context.l10n.instapayProofSubmitted);
    }
    // Failure paths emit PaymentStatus.failed on this page's cubit;
    // the terminal-state listener below pops this page with the error
    // code as outcome and the payment-method page surfaces it.
  }

  void _copyAddress(String address) {
    final l = context.l10n;
    Clipboard.setData(ClipboardData(text: address));
    _snack(l.instapayCopied);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = _cubit;
    if (cubit == null) {
      return ResponsiveScaffold(
        appBar: AppBar(),
        body: Center(child: Text(context.l10n.instapaySessionMissing)),
      );
    }
    return BlocProvider<PaymentCubit>.value(
      value: cubit,
      child: BlocConsumer<PaymentCubit, PaymentState>(
        listenWhen: (previous, current) =>
            previous.status != current.status &&
            current.status != PaymentStatus.processing,
        listener: (context, state) {
          // Terminal state: leave this page. Server-terminal messaging
          // (snackbar, navigation to order-success) belongs to
          // PaymentMethodPage below, whose own watch observes the same
          // order. A failed status additionally carries its error code
          // back as the pop outcome so page-local failures (proof
          // upload) that the parent watch cannot see are still surfaced.
          final terminal = state.status == PaymentStatus.success ||
              state.status == PaymentStatus.failed ||
              state.status == PaymentStatus.cancelled ||
              state.status == PaymentStatus.expired ||
              state.status == PaymentStatus.timedOut;
          if (terminal && !_poppedForTerminal && context.canPop()) {
            _poppedForTerminal = true;
            context.pop(InstapayInstructionsOutcome(
              errorCode: state.status == PaymentStatus.failed
                  ? state.errorMessage
                  : null,
            ));
          }
        },
        builder: (context, state) {
          final l = context.l10n;
          final scheme = Theme.of(context).colorScheme;
          final instructions = state.instructions;

          if (instructions == null) {
            // While the owned cubit resumes the session (the initiate
            // round-trip after page entry), there are no instructions
            // yet but nothing has failed: show a loading body instead of
            // the failure copy flashing on every entry (verifier P1-08).
            if (state.status == PaymentStatus.processing) {
              return ResponsiveScaffold(
                appBar: AppBar(title: Text(l.instapayInstructionsTitle)),
                body: const Center(child: CircularProgressIndicator()),
              );
            }
            return ResponsiveScaffold(
              appBar: AppBar(title: Text(l.instapayInstructionsTitle)),
              body: InstapayErrorBody(errorMessage: state.errorMessage),
            );
          }

          return ResponsiveScaffold(
            appBar: AppBar(title: Text(l.instapayInstructionsTitle)),
            body: ListView(
              padding: const EdgeInsetsDirectional.all(16),
              children: [
                // Continuity with checkout's stepper: payment is stage
                // 2 of Address → Payment → Review.
                StepIndicator(
                  steps: [l.shippingAddress, l.payment, l.reviewOrder],
                  currentStep: 1,
                  scheme: scheme,
                ),
                const SizedBox(height: 24),
                InstapayTransferCard(
                  address: instructions.instapayAddress,
                  amountText: moneyText(l, instructions.amount),
                  onCopy: () => _copyAddress(instructions.instapayAddress),
                ),
                const SizedBox(height: 24),
                InstapayProofForm(
                  referenceController: _referenceController,
                  maxReferenceLength: _maxReferenceLength,
                  hasAttachment: _attachedBytes != null,
                  attachedFileName: _attachedFileName,
                  submitted: _submitted,
                  submitting: _submitting,
                  onPickScreenshot: _pickScreenshot,
                  onSubmitProof: _submitProof,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
