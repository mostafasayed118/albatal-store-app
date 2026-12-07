import 'dart:typed_data';

import 'package:al_batal_elite/core/error/app_error.dart';
import 'package:al_batal_elite/core/error/result.dart';
import 'package:al_batal_elite/features/admin/domain/entities/admin_image_entry.dart';
import 'package:al_batal_elite/features/admin/domain/repositories/admin_repository.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_image_upload_flow.dart';
import 'package:al_batal_elite/features/admin/presentation/cubit/admin_images_cubit.dart';
import 'package:al_batal_elite/shared/services/image_compressor.dart';
import 'package:al_batal_elite/shared/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

class _MockStorage extends Mock implements StorageService {}

class _NoopCompressor implements ImageCompressor {
  const _NoopCompressor();
  @override
  Future<Uint8List> compress(List<int> bytes) async =>
      Uint8List.fromList(bytes);
}

/// Gallery fixture: paths in order, with an optional caption map.
Result<List<AdminImageEntry>> gallery(
  List<String> paths, {
  Map<String, String> alts = const {},
}) =>
    Success([
      for (final path in paths) AdminImageEntry(path: path, alt: alts[path]),
    ]);

void main() {
  late _MockAdminRepository repository;
  late _MockStorage storage;
  const productId = 'p-1';

  ProductImagePicker picker({String name = 'photo.jpg', int length = 16}) =>
      (_) async => XFile.fromData(
            Uint8List(length),
            // On the IO platform XFile.name derives from path, not the
            // ignored `name` argument.
            path: name,
          );

  AdminImagesCubit buildCubit(ProductImagePicker pick) => AdminImagesCubit(
        productId: productId,
        repository: repository,
        storage: storage,
        pickImage: pick,
        compressor: const _NoopCompressor(),
      );

  setUp(() {
    repository = _MockAdminRepository();
    storage = _MockStorage();
    registerFallbackValue(ImageSource.gallery);
    // Default load stub; individual tests override with their own fixtures.
    when(() => repository.getProductImageGallery(any()))
        .thenAnswer((_) async => gallery(const []));
    when(() => repository.getProductImagePaths(any()))
        .thenAnswer((_) async => const Success(<String>[]));
    when(() => storage.uploadProductImage(any(), any(), any(), any()))
        .thenAnswer((_) async => 'uploaded.png');
  });

  test('load publishes the gallery paths and clears a previous error',
      () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png']));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.status, AdminImagesStatus.ready);
    expect(cubit.state.paths, ['a.png', 'b.png']);
  });

  test('load decodes the caption map by path', () async {
    when(() => repository.getProductImageGallery(productId)).thenAnswer(
      (_) async => gallery(
        ['a.png', 'b.png'],
        alts: {'b.png': 'Close-up of the hem'},
      ),
    );
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.alts, {'b.png': 'Close-up of the hem'});
  });

  test('a failed load exposes the coded error', () async {
    when(() => repository.getProductImageGallery(productId)).thenAnswer(
      (_) async => const Failure(AppError('nope', code: 'images_load_failed')),
    );
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);

    await cubit.load();

    expect(cubit.state.status, AdminImagesStatus.error);
    expect(cubit.state.errorCode, 'images_load_failed');
  });

  test('upload persists the new path and emits one confirmation action',
      () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png']));
    when(() => repository.getProductImagePaths(productId))
        .thenAnswer((_) async => const Success(['a.png']));
    when(() => storage.uploadProductImage(any(), any(), any(), any()))
        .thenAnswer((_) async => 'b.png');
    when(() => repository.adminSetProductImages(productId, any()))
        .thenAnswer((_) async => const Success(null));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.upload();

    expect(cubit.state.paths, ['a.png', 'b.png']);
    expect(cubit.state.uploading, isFalse);
    expect(cubit.state.action?.kind, AdminImagesActionKind.uploaded);
    final firstId = cubit.state.action!.id;
    await cubit.upload();
    expect(cubit.state.action!.id, greaterThan(firstId));
  });

  test('a cancelled pick leaves state untouched and clears uploading',
      () async {
    final cubit = buildCubit((_) async => null);
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.upload();

    expect(cubit.state.action, isNull);
    expect(cubit.state.uploading, isFalse);
  });

  test('a rejected extension emits a keyed failure action', () async {
    final cubit = buildCubit(picker(name: 'photo.gif'));
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.upload();

    expect(cubit.state.action?.kind, AdminImagesActionKind.failed);
    expect(cubit.state.action?.l10nKey, 'adminImageUnsupportedFormat');
  });

  test('deleteAt persists the remaining paths and emits removed', () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png']));
    when(() => repository.adminSetProductImages(productId, any()))
        .thenAnswer((_) async => const Success(null));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    cubit.deleteAt(0);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.paths, ['b.png']);
    expect(cubit.state.action?.kind, AdminImagesActionKind.removed);
  });

  test('move reorders and emits updated', () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png']));
    when(() => repository.adminSetProductImages(productId, any()))
        .thenAnswer((_) async => const Success(null));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    cubit.move(0, 1);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.paths, ['b.png', 'a.png']);
    expect(cubit.state.action?.kind, AdminImagesActionKind.updated);
  });

  test('a failed persist emits a coded failure action', () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png']));
    when(() => repository.adminSetProductImages(productId, any())).thenAnswer(
      (_) async =>
          const Failure(AppError('save failed', code: 'images_save_failed')),
    );
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    cubit.deleteAt(0);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.action?.kind, AdminImagesActionKind.failed);
    expect(cubit.state.action?.error?.code, 'images_save_failed');
    expect(cubit.state.paths, ['a.png', 'b.png']);
  });

  test('out-of-range indices are ignored', () async {
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();
    cubit.deleteAt(-1);
    cubit.move(5, 0);
    expect(cubit.state.paths, isEmpty);
    expect(cubit.state.action, isNull);
  });

  test('setAlt stores the trimmed caption keyed by path', () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png']));
    when(() => repository.setProductImageAlt(productId, any(), any()))
        .thenAnswer((_) async => const Success(null));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setAlt('b.png', '  Close-up of the hem  ');

    expect(cubit.state.alts, {'b.png': 'Close-up of the hem'});
    expect(cubit.state.action?.kind, AdminImagesActionKind.updated);
    verify(() => repository.setProductImageAlt(
        productId, 'b.png', 'Close-up of the hem')).called(1);
  });

  test('setAlt with a blank string clears the caption', () async {
    when(() => repository.getProductImageGallery(productId)).thenAnswer(
      (_) async => gallery(['b.png'], alts: {'b.png': 'Old caption'}),
    );
    when(() => repository.setProductImageAlt(productId, any(), any()))
        .thenAnswer((_) async => const Success(null));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setAlt('b.png', '   ');

    expect(cubit.state.alts, isEmpty);
    verify(() => repository.setProductImageAlt(productId, 'b.png', ''))
        .called(1);
  });

  test('a failed alt write keeps the old caption and reports the code',
      () async {
    when(() => repository.getProductImageGallery(productId)).thenAnswer(
      (_) async => gallery(['b.png'], alts: {'b.png': 'Old caption'}),
    );
    when(() => repository.setProductImageAlt(productId, any(), any()))
        .thenAnswer((_) async =>
            const Failure(AppError('nope', code: 'images_save_failed')));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    await cubit.setAlt('b.png', 'New caption');

    expect(cubit.state.alts, {'b.png': 'Old caption'});
    expect(cubit.state.action?.kind, AdminImagesActionKind.failed);
    expect(cubit.state.action?.error?.code, 'images_save_failed');
  });

  test('setPrimary promotes through the RPC and mirrors the order', () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png', 'c.png']));
    when(() => repository.setProductImagePrimary(productId, any()))
        .thenAnswer((_) async => const Success(null));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    cubit.setPrimary('c.png');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.paths, ['c.png', 'a.png', 'b.png']);
    expect(cubit.state.action?.kind, AdminImagesActionKind.updated);
    verify(() => repository.setProductImagePrimary(productId, 'c.png'))
        .called(1);
    // The primary RPC is not the replace-all write.
    verifyNever(() => repository.adminSetProductImages(any(), any()));
  });

  test('setPrimary on the current primary is a no-op', () async {
    when(() => repository.getProductImageGallery(productId))
        .thenAnswer((_) async => gallery(['a.png', 'b.png']));
    final cubit = buildCubit(picker());
    addTearDown(cubit.close);
    await cubit.load();

    cubit.setPrimary('a.png');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(cubit.state.paths, ['a.png', 'b.png']);
    expect(cubit.state.action, isNull);
    verifyNever(() => repository.setProductImagePrimary(any(), any()));
  });

  test('state equality and copyWith keep Equatable semantics', () {
    const a = AdminImagesState();
    expect(a, const AdminImagesState());
    expect(a.copyWith(uploading: true), isNot(a));
    expect(a.copyWith(uploading: true).uploading, isTrue);
  });
}
