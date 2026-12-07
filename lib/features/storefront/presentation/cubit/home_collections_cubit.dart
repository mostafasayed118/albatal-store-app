import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/result.dart';
import '../../domain/repositories/collections_port.dart';

/// State of the home collection rails.
final class HomeCollectionsState extends Equatable {
  const HomeCollectionsState({this.collections = const []});

  /// Non-empty collections in server order; empty means "render nothing".
  final List<CollectionDetail> collections;

  @override
  List<Object?> get props => [collections];
}

/// Loads the active collections shown as rails on the home page.
///
/// Auxiliary content by contract: a failed read resolves to an empty state
/// so the home page stays intact, and a collection with no products is
/// dropped rather than rendering an empty rail.
final class HomeCollectionsCubit extends Cubit<HomeCollectionsState> {
  HomeCollectionsCubit(this._repository) : super(const HomeCollectionsState());

  final CollectionsPort _repository;

  Future<void> load() async {
    final result = await _repository.fetchActiveCollections();
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(HomeCollectionsState(
          collections:
              value.where((detail) => detail.products.isNotEmpty).toList(),
        ));
      case Failure():
        emit(const HomeCollectionsState());
    }
  }
}
