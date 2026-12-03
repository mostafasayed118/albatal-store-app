import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/repositories/admin_catalog_port.dart';
import '../../domain/repositories/admin_collections_port.dart';
import '../cubit/admin_collections_cubit.dart';
import '../widgets/collections/admin_collections_view.dart';

/// Admin collection management (migration 092).
///
/// The router resolves both ports at the composition root; widget tests
/// can inject the cubit outright. Body lives in
/// [AdminCollectionsView] (one widget per file).
class AdminCollectionsPage extends StatefulWidget {
  const AdminCollectionsPage({
    super.key,
    this.cubit,
    this.repository,
    this.catalogRepository,
  }) : assert(
          cubit != null || (repository != null && catalogRepository != null),
          'Provide either cubit or both repositories.',
        );

  final AdminCollectionsCubit? cubit;
  final AdminCollectionsPort? repository;
  final AdminCatalogPort? catalogRepository;

  @override
  State<AdminCollectionsPage> createState() => _AdminCollectionsPageState();
}

class _AdminCollectionsPageState extends State<AdminCollectionsPage> {
  late final AdminCollectionsCubit _cubit;
  bool _ownsCubit = false;

  @override
  void initState() {
    super.initState();
    final injected = widget.cubit;
    _cubit = injected ??
        AdminCollectionsCubit(
          repository: widget.repository!,
          catalogRepository: widget.catalogRepository!,
        );
    _ownsCubit = injected == null;
    _cubit.load();
  }

  @override
  void dispose() {
    if (_ownsCubit) _cubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AdminCollectionsCubit>.value(
      value: _cubit,
      // The router always injects repositories (or a [cubit] in tests) —
      // the view never service-locates (audit DIP: no getIt in views).
      child: const AdminCollectionsView(),
    );
  }
}
