part of '../../pages/admin_instapay_reviews_page.dart';

/// One queue row: payer, order handle, total, reference, submission time,
/// proof preview and the two review actions.
final class _ProofCard extends StatelessWidget {
  const _ProofCard({
    required this.proof,
    required this.repository,
    required this.reviewing,
    required this.scanning,
    required this.ocr,
    required this.onScan,
    required this.onApprove,
    required this.onReject,
  });

  final InstapayProof proof;
  final bool scanning;
  final InstapayOcrResult? ocr;
  final VoidCallback onScan;
  final AdminInstapayPort? repository;
  final bool reviewing;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return AppCard(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ProofThumbnail(proof: proof, repository: repository),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        proof.customerName,
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${l.adminInstapayOrder} #${proof.shortOrderId}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        moneyText(l, proof.total),
                        style: theme.textTheme.titleSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (proof.reference != null) ...[
              _LabeledValue(
                label: l.adminInstapayReference,
                value: proof.reference!,
              ),
              const SizedBox(height: 8),
            ],
            _LabeledValue(
              label: l.adminInstapaySubmittedAt,
              value: AppDateFormats.dayMonthYearTime(l.localeName)
                  .format(proof.createdAt),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: reviewing || scanning ? null : onScan,
                icon: scanning
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.document_scanner_outlined),
                label: Text(l.adminOcrScan),
              ),
            ),
            if (ocr != null) ...[
              const SizedBox(height: 8),
              _OcrHints(result: ocr!),
            ],
            const SizedBox(height: 12),
            if (reviewing)
              const Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: EdgeInsetsDirectional.all(8),
                  child: SizedBox(
                    height: 24,
                    width: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: onReject,
                      icon: const Icon(Icons.close),
                      label: Text(l.adminInstapayReject),
                    ),
                    FilledButton.icon(
                      onPressed: onApprove,
                      icon: const Icon(Icons.check),
                      label: Text(l.adminInstapayApprove),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// OCR output as hints, never as a decision: the amounts the receipt may

/// shared [Row], so a long reference wraps instead of overflowing.
final class _LabeledValue extends StatelessWidget {
  const _LabeledValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        Text(value, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

/// Proof preview: loading spinner, signed-URL image, or a distinct
