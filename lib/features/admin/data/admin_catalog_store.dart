import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/entities/money.dart';
import '../../../../core/error/app_error.dart';
import '../../../../core/error/failure_codes.dart';
import '../../../../core/error/result.dart';
import '../domain/entities/admin_catalog.dart';
import '../domain/entities/admin_image_entry.dart';
import '../domain/entities/admin_variant.dart';
import '../domain/repositories/admin_catalog_port.dart';
import 'admin_mappers.dart';

/// Catalog management reads/writes for [SupabaseAdminRepository].
///
/// Implements [AdminCatalogPort] against Supabase; the facade keeps the
/// `AdminRepository` surface and delegates here unchanged.
final class SupabaseAdminCatalog implements AdminCatalogPort {
  SupabaseAdminCatalog({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  /// Bounded admin product list page (first 100 rows by name).
  static const _adminProductsLimit = 100;

  static const _adminProductSelect =
      'id, name, slug, description, composition, care, origin, category_id, '
      'base_price, is_active, width_cm, gsm, sell_by_length, min_cut_meters, '
      'color_name, categories(name)';

  @override
  Future<Result<void>> updateStock(String variantId, int newStock) =>
      Result.guard<void>(() async {
        await _client
            .from('product_variants')
            .update({'stock': newStock}).eq('id', variantId);
      }, 'Failed to update stock', code: kAdminStockUpdateFailed);

  @override
  Future<Result<List<AdminProduct>>> getAllProducts() => Result.guard(() async {
        // Bounded like the storefront fetchProducts(limit: 100) so a large
        // products table cannot stall the admin list: first 100 rows by
        // name via an explicit range page (audit residual P4).
        final rows = await _client
            .from('products')
            .select(_adminProductSelect)
            .order('name')
            .limit(_adminProductsLimit)
            .range(0, _adminProductsLimit - 1);
        // Static type is already List (typed Postgrest builder) — per-row
        // safety lives in the mappers (whereType/optString), same as before.
        return AdminMappers.productsFromRows(rows);
      }, 'Failed to load products', code: kAdminProductsLoadFailed);

  @override
  Future<Result<AdminProduct?>> getProductById(String productId) =>
      Result.guard(() async {
        final rows = await _client
            .from('products')
            .select(_adminProductSelect)
            .eq('id', productId)
            .limit(1);
        if (rows.isEmpty) return null;
        return AdminMappers.productsFromRows(rows).first;
      }, 'Failed to load product', code: kAdminProductLoadFailed);

  @override
  Future<Result<List<AdminCategory>>> getAllCategories() =>
      Result.guard(() async {
        final rows = await _client
            .from('categories')
            .select('id, name, slug, sort_order, is_active')
            .order('sort_order');
        return AdminMappers.categoriesFromRows(rows);
      }, 'Failed to load categories', code: kAdminCategoriesLoadFailed);

  @override
  Future<Result<String>> adminCreateCategory({
    required String name,
    String? slug,
    int sortOrder = 0,
  }) =>
      Result.guard<String>(() async {
        final res = await _client.rpc('admin_create_category', params: {
          'p_name': name,
          'p_slug': slug,
          'p_sort_order': sortOrder,
        });
        if (res is! String || res.isEmpty) {
          // Protocol violation, same shape as the product upsert: the RPC
          // contract is "returns the new id".
          throw StateError('admin_create_category returned no category id');
        }
        return res;
      }, 'Failed to create category', code: kAdminCategorySaveFailed);

  @override
  Future<Result<void>> adminUpdateCategory({
    required String id,
    required String name,
    required String slug,
    required bool isActive,
    required int sortOrder,
  }) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_update_category', params: {
          'p_id': id,
          'p_name': name,
          'p_slug': slug,
          'p_is_active': isActive,
          'p_sort_order': sortOrder,
        });
      }, 'Failed to save category', code: kAdminCategorySaveFailed);

  @override
  Future<Result<String>> adminUpsertProduct({
    String? id,
    required String name,
    required String slug,
    String? description,
    String? composition,
    String? care,
    String? origin,
    int? widthCm,
    int? gsm,
    bool? sellByLength,
    double? minCutMeters,
    required String categoryId,
    required Money basePrice,
    required bool isActive,
  }) {
    // Client-side guard (Batch 1): reject empty identity fields and
    // non-positive prices before the RPC with the same boundary code.
    if (name.trim().isEmpty ||
        slug.trim().isEmpty ||
        categoryId.isEmpty ||
        basePrice.minorUnits <= 0) {
      return Future.value(const Failure(
          AppError('Failed to save product', code: kAdminProductSaveFailed)));
    }
    return Result.guard<String>(() async {
      final res = await _client.rpc('admin_upsert_product', params: {
        'p_id': id,
        'p_name': name,
        'p_slug': slug,
        'p_description': description,
        'p_composition': composition,
        'p_category_id': categoryId,
        'p_base_price': basePrice.minorUnits,
        'p_is_active': isActive,
        'p_sell_by_length': sellByLength,
        'p_care': care,
        'p_origin': origin,
        'p_width_cm': widthCm,
        'p_gsm': gsm,
        'p_min_cut_meters': minCutMeters,
      });
      if (res is! String || res.isEmpty) {
        // An RPC that answers without the product id is a protocol
        // violation, not a transport error — but it is reported with the
        // same message the boundary uses, so the text stays byte-identical
        // and the empty payload rides along as the cause.
        throw StateError('admin_upsert_product returned no product id');
      }
      return res;
    }, 'Failed to save product', code: kAdminProductSaveFailed);
  }

  @override
  Future<Result<String>> adminUpsertVariant({
    required String productId,
    required String size,
    required String color,
    required int stock,
    Money? priceOverride,
  }) {
    // Client-side guard (Batch 1): reject empty size/color and negative
    // stock before the RPC with the same boundary code.
    if (size.trim().isEmpty || color.trim().isEmpty || stock < 0) {
      return Future.value(const Failure(
          AppError('Failed to save variant', code: kAdminVariantSaveFailed)));
    }
    return Result.guard<String>(() async {
      final res = await _client.rpc('admin_upsert_variant', params: {
        'p_product_id': productId,
        'p_size': size,
        'p_color': color,
        'p_stock': stock,
        'p_price_override': priceOverride?.minorUnits,
      });
      if (res is! String || res.isEmpty) {
        // Same protocol-violation shape as [adminUpsertProduct]: message
        // text unchanged, empty payload recorded as the cause.
        throw StateError('admin_upsert_variant returned no variant id');
      }
      return res;
    }, 'Failed to save variant', code: kAdminVariantSaveFailed);
  }

  @override
  Future<Result<void>> adminSetProductImages(
          String productId, List<String> storagePaths) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_set_product_images', params: {
          'p_product_id': productId,
          'p_paths': storagePaths,
        });
      }, 'Failed to save images', code: kAdminImagesSaveFailed);

  @override
  Future<Result<List<AdminVariant>>> getVariants(String productId) =>
      Result.guard(() async {
        final res = await _client
            .from('product_variants')
            // Explicit columns (audit P6): only what
            // [AdminMappers.variantFromRow] reads — never `*`.
            .select('id, size, color, stock, price_override')
            .eq('product_id', productId)
            .order('size');
        return AdminMappers.variantsFromRows(res);
      }, 'Failed to load variants', code: kAdminVariantsLoadFailed);

  @override
  Future<Result<List<String>>> getProductImagePaths(String productId) =>
      Result.guard(() async {
        final res = await _client
            .from('product_images')
            .select('storage_path')
            .eq('product_id', productId)
            .order('sort_order');
        return AdminMappers.imagePathsFromRows(res);
      }, 'Failed to load images', code: kAdminImagesLoadFailed);

  @override
  Future<Result<List<AdminImageEntry>>> getProductImageGallery(
          String productId) =>
      Result.guard(() async {
        final res = await _client
            .from('product_images')
            .select('storage_path, alt_text')
            .eq('product_id', productId)
            .order('sort_order');
        return AdminMappers.imageGalleryFromRows(res);
      }, 'Failed to load images', code: kAdminImagesLoadFailed);

  @override
  Future<Result<void>> setProductImageAlt(
          String productId, String storagePath, String? alt) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_set_image_alt', params: {
          'p_product_id': productId,
          'p_storage_path': storagePath,
          'p_alt': alt,
        });
      }, 'Failed to save alt text', code: kAdminImagesSaveFailed);

  @override
  Future<Result<void>> setProductImagePrimary(
          String productId, String storagePath) =>
      Result.guard<void>(() async {
        await _client.rpc('admin_set_primary_image', params: {
          'p_product_id': productId,
          'p_storage_path': storagePath,
        });
      }, 'Failed to set the primary image', code: kAdminImagesSaveFailed);
}
