import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/responsive_shell.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/extensions/iterable_x.dart';
import '../../../../shared/routing/app_routes.dart';
import '../../domain/entities/support_channel.dart';
import '../cubit/support_cubit.dart';

/// Allowlist for support contact targets.
///
/// The WhatsApp channel must be an `https` link on `wa.me` and the email
/// channel a `mailto:` link. Anything else (`javascript:`, custom schemes,
/// other hosts, unparseable strings) is rejected so a tampered repository
/// value is never handed to the OS — the caller shows an error instead.
/// Top-level (not a closure) so the rule is unit-testable without a
/// widget tree.
bool isAllowedSupportLink(Uri uri) {
  if (uri.scheme == 'mailto') return true;
  return uri.scheme == 'https' && uri.host.toLowerCase() == 'wa.me';
}

/// Customer Support page.
///
/// Contact targets come from [SupportCubit] state — never hardcoded
/// here (live-found 2026-09-04: a fake wa.me number shipped in this
/// file), and never read from a repository in build (P2-23): the
/// router provides the cubit at the composition root.
class SupportPage extends StatelessWidget {
  const SupportPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SupportCubit, SupportState>(
      builder: (context, state) {
        final l = context.l10n;
        final channels = state.channels;
        SupportChannel? byKind(SupportChannelKind kind) =>
            channels.where((c) => c.kind == kind).firstOrNull;
        final whatsappValue = byKind(SupportChannelKind.whatsapp)?.value;
        final emailValue = byKind(SupportChannelKind.email)?.value;
        return Scaffold(
          appBar: AppBar(title: Text(l.customerSupport)),
          body: ResponsiveShell(
            child: ListView(
              padding: const EdgeInsetsDirectional.all(16),
              children: [
                if (whatsappValue != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.chat),
                      title: Text(l.whatsappSupport),
                      subtitle: Text(l.whatsappSupportDescription),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () async {
                        final uri = Uri.tryParse(whatsappValue.trim());
                        if (uri != null &&
                            isAllowedSupportLink(uri) &&
                            await canLaunchUrl(uri)) {
                          await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                        } else {
                          // Rejected targets and launch failures alike must
                          // acknowledge the tap even when no external app takes it.
                          if (context.mounted) {
                            showFloatingError(
                                context, context.l10n.couldNotOpenLink);
                          }
                        }
                      },
                    ),
                  ),
                if (whatsappValue != null) const SizedBox(height: 12),
                if (emailValue != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.email),
                      title: Text(l.emailSupport),
                      // The address itself is the subtitle: single source of
                      // truth (repository), no l10n mirror to drift.
                      subtitle: Text(emailValue),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () async {
                        final uri = Uri.tryParse('mailto:${emailValue.trim()}');
                        if (uri != null &&
                            isAllowedSupportLink(uri) &&
                            await canLaunchUrl(uri)) {
                          await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                        } else {
                          // The channel that was tapped must acknowledge the
                          // attempt even when no mail app can take it.
                          if (context.mounted) {
                            showFloatingError(
                                context, context.l10n.couldNotOpenLink);
                          }
                        }
                      },
                    ),
                  ),
                if (emailValue != null) const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.help_outline),
                    title: Text(l.faq),
                    subtitle: Text(l.faqDescription),
                    // Drill-in chevron points in the reading direction (flips in RTL).
                    trailing: Icon(context.directionalTrailingIcon),
                    onTap: () {
                      showConfirmation(context, l.comingSoon);
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: Text(l.privacyPolicy),
                    trailing: Icon(context.directionalTrailingIcon),
                    onTap: () => context.push(Routes.privacyPolicy),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(l.termsOfService),
                    trailing: Icon(context.directionalTrailingIcon),
                    onTap: () => context.push(Routes.terms),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.local_shipping_outlined),
                    title: Text(l.shippingPolicy),
                    trailing: Icon(context.directionalTrailingIcon),
                    onTap: () => context.push(Routes.shippingPolicy),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.assignment_return_outlined),
                    title: Text(l.returnsPolicy),
                    trailing: Icon(context.directionalTrailingIcon),
                    onTap: () => context.push(Routes.returnsPolicy),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
