import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../../domain/repositories/collections_port.dart';

enum CollectionStatus { initial, loading, ready, notFound, error }

final class CollectionState extends Equatable {
  const CollectionState({
    this.status = CollectionStatus.initial,
    this.detail,
  });

  final CollectionStatus status;
  final CollectionDetail? detail;

  @override
  List<Object?> get props => [status, detail];
}

final class CollectionCubit extends Cubit<CollectionState> {
  CollectionCubit(this._repository) : super(const CollectionState());

  final CollectionsPort _repository;
  String? _collectionId;

  Future<void> load(String collectionId) async {
    if (isClosed) return;
    _collectionId = collectionId;
    emit(const CollectionState(status: CollectionStatus.loading));
    try {
      final result = await _repository.fetchCollection(collectionId);
      // The route can be popped while the read is in flight (emitting then
      // throws), and a late answer for an older id must not replace the
      // collection that is now on screen.
      if (isClosed || _collectionId != collectionId) return;
      switch (result) {
        case Success(:final value):
          emit(CollectionState(
            status: CollectionStatus.ready,
            detail: value,
          ));
        case Failure(:final error):
          // RLS hides inactive/missing rows, so `not_found` is terminal:
          // a stale shared link must not offer a Retry that can never work.
          emit(CollectionState(
            status: error.code == kFailureNotFound
                ? CollectionStatus.notFound
                : CollectionStatus.error,
          ));
      }
    } catch (_) {
      if (isClosed || _collectionId != collectionId) return;
      emit(const CollectionState(status: CollectionStatus.error));
    }
  }

  Future<void> reload() async {
    final collectionId = _collectionId;
    if (collectionId == null) return;
    await load(collectionId);
  }
}
