import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/result.dart';
import '../../domain/repositories/collections_port.dart';

enum CollectionStatus { initial, loading, ready, error }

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
    _collectionId = collectionId;
    emit(const CollectionState(status: CollectionStatus.loading));
    try {
      switch (await _repository.fetchCollection(collectionId)) {
        case Success(:final value):
          emit(CollectionState(
            status: CollectionStatus.ready,
            detail: value,
          ));
        case Failure():
          emit(const CollectionState(status: CollectionStatus.error));
      }
    } catch (_) {
      emit(const CollectionState(status: CollectionStatus.error));
    }
  }

  Future<void> reload() async {
    final collectionId = _collectionId;
    if (collectionId == null) return;
    await load(collectionId);
  }
}
