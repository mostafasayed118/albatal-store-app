import 'package:flutter/material.dart';

import '../../../../generated/l10n/app_localizations.dart';
import 'info_card.dart';

/// Loom authenticity note on screen 10.
///
/// Light only: the Checkpoint A Light frame shows it and the Dark frame
/// omits it, and each theme is judged against its own reference.
class AuthenticityNote extends StatelessWidget {
  const AuthenticityNote({super.key, required this.l, required this.scheme});
  final AppLocalizations l;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      key: const Key('details_authenticity_note'),
      icon: Icons.verified_outlined,
      title: l.loomAuthenticityTitle,
      subtitle: l.loomAuthenticityBody,
      color: scheme.secondary,
    );
  }
}
