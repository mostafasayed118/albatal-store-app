import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:printing/printing.dart';

import '../../../../core/entities/order.dart';
import '../../../../shared/components/app_card.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/invoice/invoice_labels.dart';
import '../../../../shared/invoice/invoice_pdf_builder.dart';
import '../../../../shared/l10n/money_copy.dart';
import '../../../../shared/utils/app_date_formats.dart';
import '../../domain/invoice/customer_invoice_document.dart';
import '../cubit/order_invoice_loader_cubit.dart';

typedef InvoiceAssetLoader = Future<Uint8List?> Function();
typedef InvoicePdfShare = Future<void> Function(
    Uint8List bytes, String filename);
typedef InvoicePdfBuilderHook = Future<Uint8List> Function(
    Order order,
    String languageCode,
    InvoiceLabels labels,
    Uint8List? logoPng,
    Uint8List? arabicFont,
    String? dateLabel);

/// Builds the customer invoice bytes through the shared document builder.
/// [labels] is resolved by the caller from the active localizations
/// (P1-14) so the pure-Dart builder never reads locale copy itself.
Future<Uint8List> buildCustomerInvoicePdf(
        Order order,
        String languageCode,
        InvoiceLabels labels,
        Uint8List? logoPng,
        Uint8List? arabicFont,
        String? dateLabel) =>
    const InvoiceDocumentPdfBuilder().build(
      invoiceDocumentFromOrder(order),
      labels: labels,
      logoPng: logoPng,
      arabicFont: arabicFont,
      languageCode: languageCode,
      dateLabel: dateLabel,
    );

/// Loads the brand mark; a missing asset degrades to no logo.
Future<Uint8List?> loadInvoiceLogo() async {
  try {
    final logo = await rootBundle.load('assets/brand/logo_mark_on_light.png');
    return logo.buffer.asUint8List(logo.offsetInBytes, logo.lengthInBytes);
  } catch (_) {
    return null;
  }
}

/// Loads the Arabic OFL font; a missing asset degrades to null and the
/// builder then fails closed for Arabic instead of printing tofu.
Future<Uint8List?> loadInvoiceFont() async {
  try {
    final font =
        await rootBundle.load('assets/fonts/NotoSansArabic-Variable.ttf');
    return font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes);
  } catch (_) {
    return null;
  }
}

Future<void> shareInvoicePdf(Uint8List bytes, String filename) =>
    Printing.sharePdf(bytes: bytes, filename: filename);

/// Customer-facing invoice for one placed order.
///
/// Read-only: every value comes from the order snapshot passed by the
/// orders list. The PDF reuses the shared document builder, so admin and
/// customer invoices stay one implementation.
class CustomerInvoicePage extends StatelessWidget {
  const CustomerInvoicePage({
    super.key,
    required this.order,
    this.logoLoader = loadInvoiceLogo,
    this.fontLoader = loadInvoiceFont,
    this.sharePdf = shareInvoicePdf,
    this.pdfBuilder = buildCustomerInvoicePdf,
  });

  final Order order;
  final InvoiceAssetLoader logoLoader;
  final InvoiceAssetLoader fontLoader;
  final InvoicePdfShare sharePdf;
  final InvoicePdfBuilderHook pdfBuilder;

  Future<void> _share(BuildContext context) async {
    final languageCode = Localizations.localeOf(context).languageCode;
    // P1-14: resolve the PDF labels before the first await; the builder
    // runs on a background isolate and cannot read them itself.
    final labels = invoiceLabels(context.l10n);
    final arabic = InvoiceDocumentPdfBuilder.isRtl(languageCode);
    final fontBytes = arabic ? await fontLoader() : null;
    final logoBytes = await logoLoader();
    final bytes = await pdfBuilder(
      order,
      languageCode,
      labels,
      logoBytes,
      fontBytes,
      AppDateFormats.dayMonthYear(languageCode)
          .format(order.placedAt.toLocal()),
    );
    await sharePdf(bytes, 'invoice-${order.id}.pdf');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final address = order.address;
    return ResponsiveScaffold(
      appBar: AppBar(title: Text(l.customerInvoice)),
      body: ListView(
        padding: const EdgeInsetsDirectional.all(16),
        children: [
          AppCard(
            child: Padding(
              padding: const EdgeInsetsDirectional.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.customerInvoice,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text('#${order.id}'),
                  Text(
                      '${l.placedAt}: ${AppDateFormats.dayMonthYear(Localizations.localeOf(context).languageCode).format(order.placedAt.toLocal())}'),
                  if (address != null)
                    Text('${l.customer}: ${address.recipient}'),
                  if (order.paymentMethod.isNotEmpty)
                    Text('${l.paymentMethod}: ${order.paymentMethod}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Padding(
              padding: const EdgeInsetsDirectional.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in order.items) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${item.product.name} · ${item.color} · ${item.length}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                            '${item.quantity} × ${moneyText(l, item.product.price)}'),
                      ],
                    ),
                    const Divider(height: 16),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Text(l.total,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      Text(
                        moneyText(l, order.total),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: scheme.primary, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const ValueKey('customerInvoiceShare'),
            onPressed: () => _share(context),
            icon: const Icon(Icons.ios_share),
            label: Text(l.customerInvoiceShare),
          ),
        ],
      ),
    );
  }
}

/// Route entry for `/order-invoice/:id` (P2-24): renders the state of
/// the [OrderInvoiceLoaderCubit] the composition root provides. The
/// cubit resolves the order by id from the owner's history instead of
/// the snapshot crossing the route boundary through `extra`; an unknown
/// id (or a failed read) shows the shared error state with a retry, and
/// success renders the unchanged [CustomerInvoicePage].
class OrderInvoiceLoaderPage extends StatelessWidget {
  const OrderInvoiceLoaderPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocBuilder<OrderInvoiceLoaderCubit, OrderInvoiceLoaderState>(
      builder: (context, state) => switch (state) {
        OrderInvoiceReady(:final order) => CustomerInvoicePage(order: order),
        OrderInvoiceLoading() => Scaffold(
            appBar: AppBar(title: Text(l.customerInvoice)),
            body: const FeedbackView(type: FeedbackViewType.loading),
          ),
        OrderInvoiceError() => Scaffold(
            appBar: AppBar(title: Text(l.customerInvoice)),
            body: FeedbackView(
              type: FeedbackViewType.error,
              onAction: () => context.read<OrderInvoiceLoaderCubit>().reload(),
            ),
          ),
      },
    );
  }
}
