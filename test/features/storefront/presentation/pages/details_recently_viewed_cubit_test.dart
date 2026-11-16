import 'package:al_batal_elite/features/storefront/presentation/cubit/cart_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/recently_viewed_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/cubit/wishlist_cubit.dart';
import 'package:al_batal_elite/features/storefront/presentation/pages/details_page.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations.dart';
import 'package:al_batal_elite/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/local_catalog_repository.dart';
import '../../../../helpers/memory_storefront_persistence.dart';
import '../../../../helpers/noop_share_services.dart';
import '../../../../helpers/recently_viewed_store_stub.dart';

void main() {
  testWidgets('opening details updates the app-scoped recently-viewed cubit',
      (tester) async {
    final cubit = RecentlyViewedCubit(store: MemoryRecentlyViewedStore());
    addTearDown(cubit.close);
    final persistence = MemoryStorefrontPersistence();

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => WishlistCubit(persistence)),
          BlocProvider(create: (_) => CartCubit(persistence)),
        ],
        child: DetailsPage(
          id: 'silk-01',
          catalogRepository: LocalCatalogRepository(),
          whatsappShareService: const NoOpWhatsAppShareService(),
          shareService: const NoOpShareService(),
          onViewed: cubit.record,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(cubit.state.products.map((p) => p.id), contains('silk-01'));
  });
}
