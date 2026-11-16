import 'package:al_batal_elite/features/auth/presentation/pages/profile_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fakes.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('auth and session: sign in, profile, sign out wipes state',
      (tester) async {
    // Step 1 — launch and confirm the guest profile.
    await pumpRealApp(tester);
    await tapNav(tester, 'Profile');
    expect(find.byType(ProfilePage), findsOneWidget);

    // Step 2 — sign in through the fake auth repository.
    await signInThroughUi(tester);

    // Step 3 — the authenticated profile shows the fake profile name.
    expect(find.text('Mona'), findsWidgets);

    // Step 4 — sign out (button is "Log Out") and assert the previous
    // user's data is gone. Sign-out routes home, so return to Profile.
    final signOut = find.text('Log Out');
    expect(signOut, findsOneWidget);
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    await tapNav(tester, 'Profile');

    expect(find.textContaining('Sign in to view your profile'), findsWidgets,
        reason: 'guest profile replaces the previous user after sign-out');
    expect(find.text('Mona'), findsNothing,
        reason: 'session-reset regression: cached profile is cleared');
  });
}
