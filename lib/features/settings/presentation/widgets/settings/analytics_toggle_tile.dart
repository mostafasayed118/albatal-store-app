import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../shared/extensions/build_context_x.dart';
import '../../cubit/settings_cubit.dart';

/// Anonymous usage-analytics opt-in (Phase 3).
///
/// State lives in [SettingsCubit]; the page never touches AnalyticsService
/// or the prefs store directly (same rule as the notification tile).
/// Default ON — OWNER DECISION for the target market.
final class AnalyticsToggleTile extends StatelessWidget {
  const AnalyticsToggleTile({super.key});

  @override
  Widget build(BuildContext context) {
    final enabled = context.watch<SettingsCubit>().state.analyticsEnabled;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(context.l10n.analyticsSharingTitle),
      subtitle: Text(context.l10n.analyticsSharingSubtitle),
      value: enabled,
      onChanged: (value) =>
          context.read<SettingsCubit>().toggleAnalytics(value),
    );
  }
}
