import 'package:flutter/material.dart';

import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/extensions/build_context_x.dart';

/// Frequently Asked Questions page.
///
/// Answers are grounded in the shipped policy pages (shipping, returns,
/// privacy, terms) so the FAQ never promises something the legal pages
/// contradict. Content is l10n-only; the page owns no state beyond the
/// [ExpansionTile] expansion.
class FaqPage extends StatelessWidget {
  const FaqPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final entries = <(String, String)>[
      (l.faqShippingQuestion, l.faqShippingAnswer),
      (l.faqReturnsQuestion, l.faqReturnsAnswer),
      (l.faqPaymentQuestion, l.faqPaymentAnswer),
      (l.faqTrackingQuestion, l.faqTrackingAnswer),
      (l.faqWishlistQuestion, l.faqWishlistAnswer),
      (l.faqAccountQuestion, l.faqAccountAnswer),
      (l.faqPrivacyQuestion, l.faqPrivacyAnswer),
      (l.faqContactQuestion, l.faqContactAnswer),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l.faq)),
      body: ResponsiveShell(
        child: ListView.separated(
          padding: const EdgeInsetsDirectional.all(16),
          itemCount: entries.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final (question, answer) = entries[index];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                key: ValueKey(question),
                leading: const Icon(Icons.help_outline),
                title: Text(question),
                childrenPadding: const EdgeInsetsDirectional.fromSTEB(
                  16,
                  0,
                  16,
                  16,
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    answer,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
