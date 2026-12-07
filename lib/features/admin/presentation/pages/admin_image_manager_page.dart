import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:image_picker/image_picker.dart';

import '../../../../shared/components/app_button.dart';
import '../../../../shared/components/feedback.dart';
import '../../../../shared/components/feedback_view.dart';
import '../../../../shared/components/responsive_scaffold.dart';
import '../../../../shared/extensions/build_context_x.dart';
import '../../../../shared/l10n/failure_copy.dart';
import '../../../../shared/services/image_compressor.dart';
import '../../../../shared/services/storage_service.dart';
import '../../domain/repositories/admin_repository.dart';
import '../cubit/admin_image_upload_flow.dart';
import '../cubit/admin_images_cubit.dart';
import '../widgets/admin_error_feedback.dart';
import '../widgets/dashboard/admin_image_grid.dart';

export '../cubit/admin_image_upload_flow.dart' show ProductImagePicker;

Future<XFile?> defaultProductImagePick(ImageSource source) =>
    ImagePicker().pickImage(
      source: source,
      maxWidth: kMaxUploadDimension.toDouble(),
      maxHeight: kMaxUploadDimension.toDouble(),
      imageQuality: 80,
    );

/// Image manager for a single product — grid, upload, reorder, delete.
///
/// Dependencies are constructor-injected (audit P1): the router resolves
/// them at the composition root; pages never touch the locator. [cubit]
/// can be injected by widget tests. Data/flow lives in [AdminImagesCubit];
/// this widget keeps only dialogs, haptics and localized feedback.
class AdminImageManagerPage extends StatefulWidget {
  const AdminImageManagerPage({
    super.key,
    required this.productId,
    required this.repository,
    required this.storage,
    this.pickImage = defaultProductImagePick,
    this.imageCompressor,
    this.cubit,
  });
  final String productId;
  final AdminRepository repository;
  final StorageService storage;

  /// Gallery picker (injectable for tests).
  final ProductImagePicker pickImage;

  /// §4 compression pass; fail-open by contract, so a null injection
  /// (tests) degrades to a no-op compressor.
  final ImageCompressor? imageCompressor;

  /// Injected by widget tests to drive states without a platform channel.
  final AdminImagesCubit? cubit;

  @override
  State<AdminImageManagerPage> createState() => _AdminImageManagerPageState();
}

class _AdminImageManagerPageState extends State<AdminImageManagerPage> {
  late final AdminImagesCubit _cubit;
  late final bool _ownsCubit;

  @override
  void initState() {
    super.initState();
    _cubit = widget.cubit ??
        AdminImagesCubit(
          productId: widget.productId,
          repository: widget.repository,
          storage: widget.storage,
          pickImage: widget.pickImage,
          compressor: widget.imageCompressor,
        );
    _ownsCubit = widget.cubit == null;
    _cubit.load();
  }

  @override
  void dispose() {
    if (_ownsCubit) _cubit.close();
    super.dispose();
  }

  void _move(int from, int to) {
    if (from < 0 || from >= _cubit.state.paths.length) return;
    if (to < 0 || to >= _cubit.state.paths.length) return;
    hapticTap();
    _cubit.move(from, to);
  }

  void _setPrimary(int index) {
    if (index <= 0 || index >= _cubit.state.paths.length) return;
    hapticTap();
    _cubit.setPrimary(_cubit.state.paths[index]);
  }

  /// Caption editor: prefilled, capped at the server's 200 characters,
  /// and only written when the admin saves the dialog.
  Future<void> _editAlt(int index) async {
    if (index < 0 || index >= _cubit.state.paths.length) return;
    final path = _cubit.state.paths[index];
    // Let the tapped tile's frame finish rendering before pushing the
    // dialog (same slow-device guard used by the delete confirmation).
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _AltTextDialog(
        initialValue: _cubit.state.alts[path] ?? '',
      ),
    );
    if (saved == null || !mounted) return;
    await _cubit.setAlt(path, saved);
  }

  /// A single tap on the small overlay icon must not delete an image:
  /// confirm first, then confirm the outcome.
  Future<void> _delete(int index) async {
    if (index < 0 || index >= _cubit.state.paths.length) return;
    hapticWarning();
    // Let the tapped tile's frame finish rendering before pushing the
    // dialog (same slow-device guard used by the other admin dialogs).
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.adminDeleteImageTitle),
        content: Text(context.l10n.adminDeleteImageBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _cubit.deleteAt(index);
  }

  void _onAction(BuildContext context, AdminImagesAction action) {
    final l10n = context.l10n;
    switch (action.kind) {
      case AdminImagesActionKind.uploaded:
        showConfirmation(context, l10n.adminImageUploaded);
      case AdminImagesActionKind.updated:
        showConfirmation(context, l10n.adminImagesUpdated);
      case AdminImagesActionKind.removed:
        showConfirmation(context, l10n.imageRemoved);
      case AdminImagesActionKind.failed:
        final error = action.error;
        if (error != null) {
          showFloatingError(
            context,
            failureText(context.l10n,
                code: error.code,
                message: error.message,
                fallback: context.l10n.errorTitle),
          );
        } else {
          final key = action.l10nKey;
          final message = switch (key) {
            'adminImageFileEmpty' => l10n.adminImageFileEmpty,
            'adminImageUnsupportedFormat' => l10n.adminImageUnsupportedFormat,
            'adminImageTooLarge' => l10n.adminImageTooLarge,
            _ => l10n.adminImageUploadFailed,
          };
          showFloatingError(context, message);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocProvider<AdminImagesCubit>.value(
      value: _cubit,
      child: BlocListener<AdminImagesCubit, AdminImagesState>(
        listenWhen: (prev, curr) =>
            curr.action != null && prev.action?.id != curr.action?.id,
        listener: (context, state) => _onAction(context, state.action!),
        child: BlocBuilder<AdminImagesCubit, AdminImagesState>(
          builder: (context, state) {
            final body = switch (state.status) {
              AdminImagesStatus.loading ||
              AdminImagesStatus.initial =>
                const FeedbackView(type: FeedbackViewType.loading),
              AdminImagesStatus.error => AdminErrorFeedback(
                  errorCode: state.errorCode,
                  errorMessage: state.errorMessage,
                  title: l10n.adminImagesLoadFailed,
                  actionLabel: l10n.retry,
                  onRetry: _cubit.load,
                ),
              AdminImagesStatus.ready => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: state.uploading
                          ? const Center(child: CircularProgressIndicator())
                          : AppButton(
                              label: l10n.adminUploadImage,
                              icon: Icons.upload,
                              onPressed: _cubit.upload,
                            ),
                    ),
                    Expanded(
                      child: state.paths.isEmpty
                          ? FeedbackView(
                              type: FeedbackViewType.empty,
                              title: l10n.adminNoImages,
                              body:
                                  'Upload the first image so the product has a gallery on the store.',
                              actionLabel: l10n.adminUploadImage,
                              onAction: _cubit.upload,
                            )
                          : AdminImageGrid(
                              paths: state.paths,
                              storage: widget.storage,
                              alts: state.alts,
                              onMove: _move,
                              onDelete: _delete,
                              onSetPrimary: _setPrimary,
                              onEditAlt: _editAlt,
                            ),
                    ),
                  ],
                ),
            };
            return ResponsiveScaffold(
              appBar: AppBar(title: Text(l10n.productImages)),
              body: body,
            );
          },
        ),
      ),
    );
  }
}

/// Owns its controller: disposing one right after `showDialog` returns
/// trips "used after being disposed" while the route's exit animation is
/// still rebuilding the field.
class _AltTextDialog extends StatefulWidget {
  const _AltTextDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_AltTextDialog> createState() => _AltTextDialogState();
}

class _AltTextDialogState extends State<_AltTextDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.adminImageAltTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: 3,
        maxLength: 200,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: context.l10n.adminImageAltHint,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(context.l10n.save),
        ),
      ],
    );
  }
}
