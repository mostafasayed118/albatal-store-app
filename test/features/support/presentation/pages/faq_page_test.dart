import 'package:al_batal_elite/features/support/domain/entities/support_channel.dart';
import 'package:al_batal_elite/features/support/domain/repositories/support_repository.dart';
import 'package:al_batal_elite/features/support/presentation/pages/faq_page.dart';
import 'package:al_batal_elite/features/support/presentation/pages/support_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// FAQ (support): the tile used to show a "Coming Soon" dialog. These
/// tests pin the real page: questions render, an answer expands, and the
/// support tile navigates to /faq.
void main() {
  Widget harness(Widget home) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      );

  testWidgets('renders every question', (tester) async {
    await tester.pumpWidget(harness(const FaqPage()));

    const questions = [
      'How long does delivery take, and what does it cost?',
      'Can I return or exchange an item?',
      'Which payment methods do you accept?',
      'How do I track my order?',
      'How do I save an item or get notified when it is back in stock?',
      'How do I reset my password or manage my account?',
      'How is my data used, and how do I delete it?',
      'Still need help?',
    ];
    for (final question in questions) {
      await tester.scrollUntilVisible(find.text(question), 120);
      expect(find.text(question), findsOneWidget);
    }
  });

  testWidgets('expands a question to show its answer', (tester) async {
    await tester.pumpWidget(harness(const FaqPage()));

    const question = 'How do I track my order?';
    const answer = 'Open Orders from your profile to see the status of '
        'each order. We notify you when the status changes, and shipped '
        'orders show the courier and tracking number in the order details.';

    await tester.scrollUntilVisible(find.text(question), 120);
    expect(find.text(answer), findsNothing);

    await tester.tap(find.text(question));
    await tester.pumpAndSettle();

    expect(find.text(answer), findsOneWidget);
  });

  testWidgets('support FAQ tile navigates to the FAQ page', (tester) async {
    final router = GoRouter(
      initialLocation: '/support',
      routes: [
        GoRoute(
          path: '/support',
          builder: (_, __) =>
              const SupportPage(supportRepository: _NoChannels()),
        ),
        GoRoute(path: '/faq', builder: (_, __) => const FaqPage()),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Frequently Asked Questions'));
    await tester.pumpAndSettle();

    expect(find.byType(FaqPage), findsOneWidget);
    expect(router.routerDelegate.state.matchedLocation, '/faq');
  });
}

final class _NoChannels implements SupportRepository {
  const _NoChannels();

  @override
  List<SupportChannel> getChannels() => const [];
}
