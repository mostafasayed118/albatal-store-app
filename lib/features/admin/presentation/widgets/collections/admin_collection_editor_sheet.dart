import 'package:flutter/material.dart';

import '../../../../../core/entities/collection.dart';
import '../../../../../shared/components/adaptive_sheet.dart';
import '../../../../../shared/components/feedback_view.dart';
import '../../../../../shared/extensions/build_context_x.dart';
import '../../../domain/entities/admin_catalog.dart';
import '../../cubit/admin_collections_cubit.dart';

/// Edit/create sheet for one curated collection (migration 092).
///
/// The sheet owns the form controllers and the ordered selection; saving
/// goes through [AdminCollectionsCubit.save], which serializes the
/// metadata upsert and the membership replacement.
final class AdminCollectionEditorSheet extends StatefulWidget {
  const AdminCollectionEditorSheet({
    super.key,
    required this.cubit,
    required this.products,
    this.collection,
    this.initialProductIds = const [],
  });

  final AdminCollectionsCubit cubit;
  final List<AdminProduct> products;
  final Collection? collection;
  final List<String> initialProductIds;

  @override
  State<AdminCollectionEditorSheet> createState() =>
      _AdminCollectionEditorSheetState();
}

class _AdminCollectionEditorSheetState
    extends State<AdminCollectionEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _slug;
  late final TextEditingController _description;
  late final TextEditingController _imageUrl;
  late final TextEditingController _sortOrder;
  late List<String> _productIds;
  late bool _active;
  bool _saving = false;

  /// The id this sheet is editing. Starts as the opened row's id and is
  /// replaced by the id returned from a create, so a retry after a partial
  /// save updates the row instead of inserting it again.
  String? _collectionId;

  @override
  void initState() {
    super.initState();
    final collection = widget.collection;
    _collectionId = collection?.id;
    _name = TextEditingController(text: collection?.name ?? '');
    _slug = TextEditingController(text: collection?.slug ?? '');
    _description = TextEditingController(text: collection?.description ?? '');
    _imageUrl = TextEditingController(text: collection?.imageUrl ?? '');
    _sortOrder = TextEditingController(text: '${collection?.sortOrder ?? 0}');
    _active = collection?.isActive ?? true;
    _productIds = List.of(widget.initialProductIds);
  }

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _description.dispose();
    _imageUrl.dispose();
    _sortOrder.dispose();
    super.dispose();
  }

  Future<void> _pickProducts() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CollectionProductPicker(
        products: widget.products,
        initialSelected: _productIds,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _productIds = picked);
    }
  }

  Future<void> _save() async {
    if (_saving || _name.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final result = await widget.cubit.save(
      id: _collectionId,
      name: _name.text,
      slug: _slug.text,
      description: _description.text,
      imageUrl: _imageUrl.text,
      sortOrder: int.tryParse(_sortOrder.text.trim()) ?? 0,
      isActive: _active,
      productIds: _productIds,
    );
    // A create that failed after the insert still exists: keep its id so
    // Save retries the update (and the membership) instead of an insert
    // that would collide with the unique name.
    _collectionId = result.id ?? _collectionId;
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.saved) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AdaptiveSheet(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.collection == null
                  ? l.adminCollectionNew
                  : l.adminCollectionEdit,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l.adminCollectionName),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _slug,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l.adminCollectionSlug,
                helperText: l.adminCollectionSlugHint,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              maxLines: 2,
              textInputAction: TextInputAction.next,
              decoration:
                  InputDecoration(labelText: l.adminCollectionDescription),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _imageUrl,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l.adminCollectionImageUrl),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sortOrder,
              keyboardType: TextInputType.number,
              decoration:
                  InputDecoration(labelText: l.adminCollectionSortOrder),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.active),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(l.adminCollectionPickProducts),
              subtitle:
                  Text('${_productIds.length} / ${widget.products.length}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickProducts,
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  child: Text(l.cancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  // The global theme asks for Size.fromHeight(50), i.e. an
                  // infinite min width. That is right for stretch columns but
                  // a Row hands its children unbounded width, so the button
                  // would throw/never paint. Keep it intrinsic here.
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(88, 50)),
                  onPressed:
                      _saving || _name.text.trim().isEmpty ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Ordered multi-select for collection membership. Returns the selected
/// ids in the order they were added/kept.
final class _CollectionProductPicker extends StatefulWidget {
  const _CollectionProductPicker({
    required this.products,
    required this.initialSelected,
  });

  final List<AdminProduct> products;
  final List<String> initialSelected;

  @override
  State<_CollectionProductPicker> createState() =>
      _CollectionProductPickerState();
}

class _CollectionProductPickerState extends State<_CollectionProductPicker> {
  late List<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = List.of(widget.initialSelected);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AdaptiveSheet(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l.adminCollectionPickProducts,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(_selected),
                  child: Text(l.save),
                ),
              ],
            ),
          ),
          if (widget.products.isEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.all(16),
              child: FeedbackView(
                type: FeedbackViewType.empty,
                title: l.adminNoProducts,
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.products.length,
                itemBuilder: (context, index) {
                  final product = widget.products[index];
                  final checked = _selected.contains(product.id);
                  return CheckboxListTile(
                    value: checked,
                    title: Text(product.name),
                    subtitle: product.categoryName.isEmpty
                        ? null
                        : Text(product.categoryName),
                    onChanged: (value) => setState(() {
                      if (value ?? false) {
                        _selected.add(product.id);
                      } else {
                        _selected.remove(product.id);
                      }
                    }),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
