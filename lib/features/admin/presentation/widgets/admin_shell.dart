import 'package:flutter/material.dart';

import 'admin_sidebar.dart';

/// Admin route shell: the Stitch frames keep a sidebar visible on every
/// admin screen, so the rail wraps the routed page instead of living in
/// each page's `AppBar`.
///
/// Below [railBreakpoint] the child renders untouched — the phone flow
/// (dashboard hub with action tiles, back arrows from detail pushes) is the
/// designed mobile navigation and stays as it was.
final class AdminShell extends StatelessWidget {
  const AdminShell({super.key, required this.location, required this.child});

  /// Desktop-only: the admin frames are 2560px wide, and a 264px rail on a
  /// sub-1000px window would leave pages narrower than a phone.
  static const double railBreakpoint = 1000;

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < railBreakpoint) return child;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminSidebar(location: location),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(child: child),
          ],
        );
      },
    );
  }
}
