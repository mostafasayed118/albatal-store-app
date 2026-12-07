part of '../../pages/admin_instapay_reviews_page.dart';

/// show, the reference candidates, and whether one amount equals the order
/// total. The admin still approves or rejects by hand.
final class _OcrHints extends StatelessWidget {
  const _OcrHints({required this.result});

  final InstapayOcrResult result;

  /// A receipt can print several numbers (fees, balance, total). Three is
  /// enough to compare by eye without turning the card into a text dump.
  static const _maxAmounts = 3;
  static const _maxReferences = 2;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final amounts = result.amountsMinor
        .take(_maxAmounts)
        .map((m) => moneyText(l, Money(m)));
    final references = result.references.take(_maxReferences);

    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                result.matchesTotal ? Icons.check_circle : Icons.info_outline,
                size: 18,
                color: result.matchesTotal
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  result.matchesTotal ? l.adminOcrMatch : l.adminOcrNoMatch,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          if (amounts.isNotEmpty) ...[
            const SizedBox(height: 8),
            _LabeledValue(
              label: l.adminOcrAmount,
              value: amounts.join(' · '),
            ),
          ],
          if (references.isNotEmpty) ...[
            const SizedBox(height: 8),
            _LabeledValue(
              label: l.adminOcrReference,
              value: references.join(' · '),
            ),
          ],
        ],
      ),
    );
  }
}

/// Two-line label/value pair that survives large text scales and RTL: no
