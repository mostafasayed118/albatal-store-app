import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/entities/collection.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/admin_catalog.dart';
import '../../domain/repositories/admin_catalog_port.dart';
import '../../domain/repositories/admin_collections_port.dart';

enum AdminCollectionsStatus { initial, loading, ready, error }

final class AdminCollectionsState extends Equatable {
  const AdminCollectionsState({
    this.status = AdminCollectionsStatus.initial,
    this.collections = const [],
    this.products = const [],
    this.errorMessage,
    this.errorCode,
    this.saveError,
    this.saveErrorCode,
    this.saving = false,
  });

  final AdminCollectionsStatus status;
  final List<Collection> collections;

  /// Catalog candidates for the product picker (all products, including
  /// inactive rows, so an already-hidden product can stay in a set).
  final List<AdminProduct> products;

  /// Load failure. Drives the full-page error surface.
  final String? errorMessage;

  /// App-authored failure code; drives localization at the render site.
  final String? errorCode;

  /// Write failure, kept off [errorMessage] so a bounced save never blanks
  /// the already-loaded list.
  final String? saveError;
  final String? saveErrorCode;

  /// A full save (metadata + membership) is in flight.
  final bool saving;

  AdminCollectionsState copyWith({
    AdminCollectionsStatus? status,
    List<Collection>? collections,
    List<AdminProduct>? products,
    String? errorMessage,
    String? errorCode,
    String? saveError,
    String? saveErrorCode,
    bool? saving,
    bool clearSaveError = false,
  }) =>
      AdminCollectionsState(
        status: status ?? this.status,
        collections: collections ?? this.collections,
        products: products ?? this.products,
        errorMessage: errorMessage,
        errorCode: errorCode,
        saveError: clearSaveError ? null : (saveError ?? this.saveError),
        saveErrorCode:
            clearSaveError ? null : (saveErrorCode ?? this.saveErrorCode),
        saving: saving ?? this.saving,
      );

  @override
  List<Object?> get props => [
        status,
        collections,
        products,
        errorMessage,
        errorCode,
        saveError,
        saveErrorCode,
        saving
      ];
}

/// Curated collection management for the admin hub (migration 092).
class AdminCollectionsCubit extends Cubit<AdminCollectionsState> {
  AdminCollectionsCubit({
    required AdminCollectionsPort repository,
    required AdminCatalogPort catalogRepository,
  })  : _repository = repository,
        _catalogRepository = catalogRepository,
        super(const AdminCollectionsState());

  final AdminCollectionsPort _repository;
  final AdminCatalogPort _catalogRepository;

  /// Collection ids with a publish-state write in flight. A double tap on
  /// one switch sends one RPC.
  final Set<String> _pendingActive = {};

  /// Serializes full saves: a second tap while the upsert/membership pair
  /// is running is dropped instead of interleaving two writes.
  bool _saveInFlight = false;

  Future<void> load() async {
    if (isClosed) return;
    emit(state.copyWith(status: AdminCollectionsStatus.loading));
    final results = await Future.wait([
      _repository.fetchCollections(),
      _catalogRepository.getAllProducts(),
    ]);
    if (isClosed) return;
    final collections = results[0] as Result<List<Collection>>;
    final products = results[1] as Result<List<AdminProduct>>;
    switch ((collections, products)) {
      case (Success(value: final rows), Success(value: final catalog)):
        emit(state.copyWith(
          status: AdminCollectionsStatus.ready,
          collections: rows,
          products: catalog,
          errorMessage: null,
          errorCode: null,
        ));
      case (Failure(:final error), _):
        emit(state.copyWith(
          status: AdminCollectionsStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
      case (_, Failure(:final error)):
        emit(state.copyWith(
          status: AdminCollectionsStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  /// Creates ([id] null) or updates a collection and replaces its ordered
  /// membership.
  ///
  /// Returns the row id that now exists plus whether the whole save landed.
  /// A create whose membership write or trailing reload fails still returns
  /// its id: the open editor adopts it and retries as an update instead of
  /// re-inserting and dying on the collections.name unique constraint.
  Future<({bool saved, String? id})> save({
    String? id,
    required String name,
    String? slug,
    String? description,
    String? imageUrl,
    int sortOrder = 0,
    bool isActive = true,
    required List<String> productIds,
  }) async {
    if (_saveInFlight) return (saved: false, id: null);
    if (name.trim().isEmpty) return (saved: false, id: null);
    _saveInFlight = true;
    emit(state.copyWith(saving: true, clearSaveError: true));
    try {
      final upsert = await _repository.upsertCollection(
        id: id,
        name: name,
        slug: slug,
        description: description,
        imageUrl: imageUrl,
        sortOrder: sortOrder,
        isActive: isActive,
      );
      if (isClosed) return (saved: false, id: null);
      switch (upsert) {
        case Failure(:final error):
          emit(state.copyWith(
            saveError: error.message,
            saveErrorCode: error.code,
          ));
          return (saved: false, id: null);
        case Success(value: final collectionId):
          final membership = await _repository.setCollectionProducts(
            collectionId,
            productIds,
          );
          if (isClosed) return (saved: false, id: collectionId);
          switch (membership) {
            case Failure(:final error):
              emit(state.copyWith(
                saveError: error.message,
                saveErrorCode: error.code,
              ));
              return (saved: false, id: collectionId);
            case Success():
              await load();
              return (
                saved:
                    !isClosed && state.status == AdminCollectionsStatus.ready,
                id: collectionId,
              );
          }
      }
    } finally {
      _saveInFlight = false;
      if (!isClosed) emit(state.copyWith(saving: false));
    }
  }

  /// Publishes/unpublishes one collection in place.
  Future<void> setActive(String id, bool active) async {
    if (!_pendingActive.add(id)) return;
    try {
      final result = await _repository.setCollectionActive(id, active);
      if (isClosed) return;
      switch (result) {
        case Success():
          emit(state.copyWith(
            collections: state.collections
                .map((collection) => collection.id == id
                    ? collection.copyWith(isActive: active)
                    : collection)
                .toList(),
            clearSaveError: true,
          ));
        case Failure(:final error):
          emit(state.copyWith(
            saveError: error.message,
            saveErrorCode: error.code,
          ));
      }
    } finally {
      _pendingActive.remove(id);
    }
  }

  /// Ordered membership for the edit prefill. Exposed on the cubit so the
  /// view never reaches into the port itself.
  Future<Result<List<String>>> productIds(String collectionId) =>
      _repository.fetchCollectionProductIds(collectionId);

  void clearSaveError() {
    if (state.saveError == null && state.saveErrorCode == null) return;
    emit(state.copyWith(clearSaveError: true));
  }
}
