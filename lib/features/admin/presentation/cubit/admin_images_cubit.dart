import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/error/app_error.dart';
import '../../../../core/error/result.dart';
import '../../../../shared/services/image_compressor.dart';
import '../../../../shared/services/storage_service.dart';
import '../../domain/repositories/admin_repository.dart';
import '../pages/admin_image_upload_flow.dart';

enum AdminImagesStatus { initial, loading, ready, error }

enum AdminImagesActionKind { uploaded, updated, removed, failed }

/// One-shot UI feedback signal. [id] makes each action distinct so a
/// BlocListener does not replay a snackbar on an unrelated rebuild.
final class AdminImagesAction extends Equatable {
  const AdminImagesAction(
    this.id,
    this.kind, {
    this.l10nKey,
    this.error,
  });

  final int id;
  final AdminImagesActionKind kind;
  final String? l10nKey;
  final AppError? error;

  @override
  List<Object?> get props => [id, kind, l10nKey, error];
}

/// State for the per-product image manager.
final class AdminImagesState extends Equatable {
  const AdminImagesState({
    this.status = AdminImagesStatus.initial,
    this.paths = const [],
    this.alts = const {},
    this.uploading = false,
    this.errorMessage,
    this.errorCode,
    this.action,
  });

  final AdminImagesStatus status;
  final List<String> paths;

  /// Alt text keyed by storage path. Keyed rather than indexed so a
  /// reorder or a delete never shifts a caption onto the wrong image.
  final Map<String, String> alts;
  final bool uploading;
  final String? errorMessage;
  final String? errorCode;
  final AdminImagesAction? action;

  AdminImagesState copyWith({
    AdminImagesStatus? status,
    List<String>? paths,
    Map<String, String>? alts,
    bool? uploading,
    String? errorMessage,
    String? errorCode,
    AdminImagesAction? action,
    bool clearAction = false,
  }) =>
      AdminImagesState(
        status: status ?? this.status,
        paths: paths ?? this.paths,
        alts: alts ?? this.alts,
        uploading: uploading ?? this.uploading,
        errorMessage: errorMessage,
        errorCode: errorCode,
        action: clearAction ? null : (action ?? this.action),
      );

  @override
  List<Object?> get props =>
      [status, paths, alts, uploading, errorMessage, errorCode, action];
}

/// Owns the image gallery state for one product. The previous page's
/// serialized `_mutationQueue`, double-upload guard and confirmation/
/// error copy are preserved here; the page only drives the dialog and
/// renders localized feedback from [AdminImagesState.action].
class AdminImagesCubit extends Cubit<AdminImagesState> {
  AdminImagesCubit({
    required this.productId,
    required AdminRepository repository,
    required this.storage,
    required this.pickImage,
    this.compressor,
  })  : _repository = repository,
        super(const AdminImagesState());

  final String productId;
  final AdminRepository _repository;
  final StorageService storage;
  final ProductImagePicker pickImage;
  final ImageCompressor? compressor;

  Future<void> _mutationQueue = Future<void>.value();
  int _actionId = 0;

  AdminImagesAction _nextAction(
    AdminImagesActionKind kind, {
    String? l10nKey,
    AppError? error,
  }) =>
      AdminImagesAction(
        ++_actionId,
        kind,
        l10nKey: l10nKey,
        error: error,
      );

  Future<void> _serialized(Future<void> Function() action) async {
    final previous = _mutationQueue;
    final completer = Completer<void>();
    _mutationQueue = previous.then((_) async {
      if (isClosed) {
        completer.complete();
        return;
      }
      try {
        await action();
      } catch (_) {
        // The previous page's serialized queue caught thrown mutations
        // and surfaced a generic localized message. Reproduce that here.
        if (!isClosed) {
          emit(state.copyWith(
            action: _nextAction(
              AdminImagesActionKind.failed,
              l10nKey: 'adminImageUploadFailed',
            ),
          ));
        }
      }
      completer.complete();
    });
    await completer.future;
  }

  Future<void> load() async {
    emit(state.copyWith(
      status: AdminImagesStatus.loading,
      errorMessage: null,
      errorCode: null,
    ));
    final result = await _repository.getProductImageGallery(productId);
    if (isClosed) return;
    switch (result) {
      case Success(:final value):
        emit(state.copyWith(
          status: AdminImagesStatus.ready,
          paths: value.map((entry) => entry.path).toList(growable: false),
          alts: {
            for (final entry in value)
              if (entry.alt != null) entry.path: entry.alt!,
          },
        ));
      case Failure(:final error):
        emit(state.copyWith(
          status: AdminImagesStatus.error,
          errorMessage: error.message,
          errorCode: error.code,
        ));
    }
  }

  Future<void> upload() async {
    if (state.uploading) return;
    emit(state.copyWith(uploading: true));
    await _serialized(() async {
      final outcome = await runAdminImageUpload(
        productId: productId,
        pickImage: pickImage,
        compressor: compressor,
        storage: storage,
        repository: _repository,
      );
      if (isClosed) return;
      switch (outcome) {
        case AdminUploadCancelled():
          break;
        case AdminUploadSuccess(:final paths):
          emit(state.copyWith(
            paths: paths,
            alts: {
              for (final path in paths)
                if (state.alts[path] != null) path: state.alts[path]!,
            },
            action: _nextAction(AdminImagesActionKind.uploaded),
          ));
        case AdminUploadError(:final l10nKey, :final error):
          emit(state.copyWith(
            action: _nextAction(
              AdminImagesActionKind.failed,
              l10nKey: l10nKey,
              error: error,
            ),
          ));
      }
    });
    if (!isClosed) emit(state.copyWith(uploading: false));
  }

  /// Reorders an image; the copied path identity is re-resolved inside the
  /// serialized queue exactly as the page previously did.
  void move(int from, int to) {
    if (from < 0 || from >= state.paths.length) return;
    if (to < 0 || to >= state.paths.length) return;
    final path = state.paths[from];
    unawaited(_serialized(() async {
      final current = state.paths.indexOf(path);
      if (current < 0 || to < 0 || to >= state.paths.length) return;
      final next = List<String>.of(state.paths)..removeAt(current);
      next.insert(to, path);
      await _persist(next, AdminImagesActionKind.updated);
    }));
  }

  /// Deletes by stable path identity. The page confirms before calling.
  void deleteAt(int index) {
    if (index < 0 || index >= state.paths.length) return;
    final path = state.paths[index];
    unawaited(_serialized(() async {
      final current = state.paths.indexOf(path);
      if (current < 0) return;
      final next = List<String>.of(state.paths)..removeAt(current);
      await _persist(next, AdminImagesActionKind.removed);
    }));
  }

  /// Saves one caption. The local map mirrors the server's trim/clear
  /// contract so the tile never shows copy the database dropped.
  Future<void> setAlt(String path, String? alt) async {
    if (!state.paths.contains(path)) return;
    final trimmed = alt?.trim() ?? '';
    await _serialized(() async {
      final result =
          await _repository.setProductImageAlt(productId, path, trimmed);
      if (isClosed) return;
      switch (result) {
        case Success():
          final next = Map<String, String>.of(state.alts);
          if (trimmed.isEmpty) {
            next.remove(path);
          } else {
            next[path] = trimmed;
          }
          emit(state.copyWith(
            alts: next,
            action: _nextAction(AdminImagesActionKind.updated),
          ));
        case Failure(:final error):
          emit(state.copyWith(
            action: _nextAction(AdminImagesActionKind.failed, error: error),
          ));
      }
    });
  }

  /// Promotes [path] to slot 0 through the dedicated RPC, then mirrors
  /// the server order locally (the chosen image first, the rest in their
  /// existing relative order).
  void setPrimary(String path) {
    if (!state.paths.contains(path)) return;
    unawaited(_serialized(() async {
      final current = state.paths.indexOf(path);
      if (current <= 0) return;
      final result = await _repository.setProductImagePrimary(productId, path);
      if (isClosed) return;
      switch (result) {
        case Success():
          final next = List<String>.of(state.paths)..removeAt(current);
          next.insert(0, path);
          emit(state.copyWith(
            paths: next,
            action: _nextAction(AdminImagesActionKind.updated),
          ));
        case Failure(:final error):
          emit(state.copyWith(
            action: _nextAction(AdminImagesActionKind.failed, error: error),
          ));
      }
    }));
  }

  Future<void> _persist(List<String> paths, AdminImagesActionKind kind) async {
    final result = await _repository.adminSetProductImages(productId, paths);
    if (isClosed) return;
    switch (result) {
      case Success():
        emit(state.copyWith(
          paths: List.of(paths),
          // Drop captions for paths the save removed; keep the rest by
          // path so a reorder never moves a caption to another image.
          alts: {
            for (final path in paths)
              if (state.alts[path] != null) path: state.alts[path]!,
          },
          action: _nextAction(kind),
        ));
      case Failure(:final error):
        emit(state.copyWith(
          action: _nextAction(AdminImagesActionKind.failed, error: error),
        ));
    }
  }
}
