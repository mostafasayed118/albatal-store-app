import '../../../../core/entities/money.dart';
import '../../../../core/utils/safe_parse.dart';
import '../../../../shared/services/logger.dart';
import '../domain/entities/admin_catalog.dart';
import '../domain/entities/admin_image_entry.dart';
import '../domain/entities/admin_order.dart';
import '../domain/entities/admin_variant.dart';
import '../domain/entities/instapay_proof.dart';
import '../domain/entities/low_stock_variant.dart';
import '../domain/entities/paymob_refund_review.dart';

/// Maps raw Supabase row/RPC payloads into typed admin domain entities.
///
/// Every cast lives here — the repository, cubit, and pages never touch
/// `Map<String, dynamic>`. Mapping is defensive: payload fields are read
/// with `is` type tests and helpers ([optString], [optInt]), never bare
/// `as` casts — a wrong runtime type (e.g. a string in a numeric column)
/// must degrade to a safe default, not throw inside the widget tree.
class AdminMappers {
  AdminMappers._();

  /// Maps a queue row (`orders` + joined `profiles(full_name)` +
  /// `order_items(id)` array, or the same shape from the detail query).
  ///
  /// Precondition: `row['id']` is a non-null String (the repository
  /// filters id-less rows before calling this).
  static AdminOrder orderFromRow(
    Map<String, dynamic> row, {
    List<AdminOrderItem> items = const [],
  }) {
    final placedRaw = row['placed_at'];
    final placedAt = placedRaw is String ? DateTime.tryParse(placedRaw) : null;
    final orderItems = row['order_items'];
    final snapshot = row['address_snapshot'];
    return AdminOrder(
      // Repository filters id-less rows before calling; optString keeps a
      // single malformed row from throwing inside the widget tree.
      id: optString(row, 'id') ?? '',
      status: AdminOrderStatus.fromName(row['status']),
      total: Money(optInt(row, 'total') ?? 0),
      placedAt: placedAt ?? DateTime.now(),
      customerName: _nonBlank(_customerName(row)),
      customerId: _customerId(row),
      customerTier: _customerTier(row),
      paymentMethod: optString(row, 'payment_method'),
      itemCount: orderItems is List ? orderItems.length : items.length,
      items: items,
      trackingNumber:
          optString(row, 'tracking_number') ?? optString(row, 'payment_id'),
      carrier: optString(row, 'carrier'),
      refundNeeded: safeBool(row, 'refund_needed'),
      address: snapshot is Map ? addressFromSnapshot(safeMap(snapshot)) : null,
    );
  }

  /// Maps an order-detail row (`orders` + `order_items(*)` +
  /// `profiles(id, full_name, membership_tier)`) into a fully-populated
  /// [AdminOrder].
  static AdminOrder orderDetailFromRow(Map<String, dynamic> row) {
    final itemsRaw = row['order_items'];
    final items = itemsRaw is List
        ? itemsRaw
            .whereType<Map>()
            .map((m) => orderItemFromRow(m.cast<String, dynamic>()))
            .toList()
        : const <AdminOrderItem>[];
    return orderFromRow(row, items: items);
  }

  /// Maps one `order_items(*)` row into an [AdminOrderItem].
  static AdminOrderItem orderItemFromRow(Map<String, dynamic> row) {
    return AdminOrderItem(
      productName: optString(row, 'product_name') ?? 'Unknown',
      size: optString(row, 'size') ?? '',
      color: optString(row, 'color') ?? '',
      quantity: optInt(row, 'quantity') ?? 0,
      unitPrice: Money(optInt(row, 'unit_price') ?? 0),
    );
  }

  /// Maps the `address_snapshot` jsonb column into an [AdminOrderAddress].
  static AdminOrderAddress? addressFromSnapshot(
    Map<String, dynamic>? snapshot,
  ) {
    if (snapshot == null) return null;
    final recipient = optString(snapshot, 'recipient') ?? '';
    final line = optString(snapshot, 'line') ?? '';
    final city = optString(snapshot, 'city') ?? '';
    if (recipient.isEmpty && line.isEmpty && city.isEmpty) return null;
    return AdminOrderAddress(
      recipient: recipient,
      line: line,
      city: city,
      country: optString(snapshot, 'country') ?? '',
    );
  }

  /// Maps one `get_low_stock_products` RPC row into a [LowStockVariant].
  /// Returns null for rows missing the variant id (cannot be updated).
  static LowStockVariant? lowStockVariantFromRow(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is! String || id.isEmpty) return null;
    return LowStockVariant(
      variantId: id,
      productName: optString(row, 'product_name') ?? 'Unknown',
      size: optString(row, 'variant_size') ?? '',
      color: optString(row, 'variant_color') ?? '',
      stock: optInt(row, 'current_stock') ?? 0,
    );
  }

  /// Maps a list of low-stock rows, skipping unmappable entries.
  static List<LowStockVariant> lowStockVariantsFromRows(
    List<dynamic> rows,
  ) =>
      rows
          .whereType<Map<String, dynamic>>()
          .map(lowStockVariantFromRow)
          .whereType<LowStockVariant>()
          .toList();

  /// Maps one `product_variants` row into an [AdminVariant].
  /// Returns null for rows missing the variant id (cannot be edited).
  static AdminVariant? variantFromRow(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is! String || id.isEmpty) return null;
    final overrideMinor = optInt(row, 'price_override');
    return AdminVariant(
      variantId: id,
      size: optString(row, 'size') ?? '',
      color: optString(row, 'color') ?? '',
      stock: optInt(row, 'stock') ?? 0,
      priceOverride: overrideMinor != null && overrideMinor > 0
          ? Money(overrideMinor)
          : null,
    );
  }

  /// Maps a list of variant rows, skipping unmappable entries.
  static List<AdminVariant> variantsFromRows(List<dynamic> rows) => rows
      .whereType<Map<String, dynamic>>()
      .map(variantFromRow)
      .whereType<AdminVariant>()
      .toList();

  /// Extracts non-blank `storage_path` strings from `product_images` rows.
  /// Blank or mistyped paths are skipped — they render nothing useful.
  static List<String> imagePathsFromRows(List<dynamic> rows) => rows
      .whereType<Map<String, dynamic>>()
      .map((row) => optString(row, 'storage_path'))
      .whereType<String>()
      .where((path) => path.trim().isNotEmpty)
      .toList();

  /// Maps `product_images` rows (`storage_path`, `alt_text`) in query
  /// order. A blank alt is decoded as "no caption", never as empty copy.
  static List<AdminImageEntry> imageGalleryFromRows(List<dynamic> rows) => rows
      .whereType<Map<String, dynamic>>()
      .map((row) {
        final path = optString(row, 'storage_path');
        if (path == null || path.trim().isEmpty) return null;
        final alt = optString(row, 'alt_text')?.trim();
        return AdminImageEntry(
          path: path,
          alt: (alt == null || alt.isEmpty) ? null : alt,
        );
      })
      .whereType<AdminImageEntry>()
      .toList();

  /// Maps one `products` row (with joined `categories(name)`) into an
  /// [AdminProduct].
  ///
  /// Precondition: `row['id']` is a non-null String (the repository
  /// filters id-less rows before calling this, same contract as the
  /// order queue). The admin catalog list must show inactive products
  /// too — they are exactly what needs un-hiding — so unlike the
  /// storefront list there is no active-only filter upstream.
  static AdminProduct productFromRow(Map<String, dynamic> row) {
    final category = row['categories'];
    final basePriceMinor = optInt(row, 'base_price');
    final id = optString(row, 'id') ?? '';
    // Fail-closed money boundary (audit Top-5 #4): a missing/non-positive
    // price is corrupt data, not a free product — render zero but log so
    // the catalog team sees it. Absurd values (>999M minor ≈ 9.99M EGP)
    // are clamped to zero for the same reason; the server (068/073)
    // rejects them on write.
    Money basePrice;
    if (basePriceMinor == null || basePriceMinor <= 0) {
      if (basePriceMinor != null) {
        Log.w('admin product $id has non-positive base_price $basePriceMinor');
      }
      basePrice = Money.zero;
    } else if (basePriceMinor > 999999999) {
      Log.w('admin product $id base_price $basePriceMinor exceeds cap');
      basePrice = Money.zero;
    } else {
      basePrice = Money(basePriceMinor);
    }
    return AdminProduct(
      id: id,
      name: optString(row, 'name') ?? '',
      slug: optString(row, 'slug') ?? '',
      categoryId: optString(row, 'category_id') ?? '',
      categoryName: category is Map ? optString(category, 'name') ?? '' : '',
      basePrice: basePrice,
      isActive: safeBool(row, 'is_active'),
      description: optString(row, 'description'),
      composition: optString(row, 'composition'),
      care: optString(row, 'care'),
      origin: optString(row, 'origin'),
      widthCm: optInt(row, 'width_cm'),
      gsm: optInt(row, 'gsm'),
      sellByLength: safeBool(row, 'sell_by_length'),
      minCutMeters: optDouble(row, 'min_cut_meters'),
      colorName: optString(row, 'color_name'),
    );
  }

  /// Maps a list of product rows, skipping id-less entries.
  static List<AdminProduct> productsFromRows(List<dynamic> rows) => rows
      .whereType<Map<String, dynamic>>()
      .where((row) {
        final id = optString(row, 'id');
        return id != null && id.isNotEmpty;
      })
      .map(productFromRow)
      .toList();

  /// Maps one `categories` row into an [AdminCategory].
  ///
  /// Same id precondition as [productFromRow].
  static AdminCategory categoryFromRow(Map<String, dynamic> row) {
    final sortRaw = row['sort_order'];
    return AdminCategory(
      id: optString(row, 'id') ?? '',
      name: optString(row, 'name') ?? '',
      isActive: safeBool(row, 'is_active'),
      slug: optString(row, 'slug') ?? '',
      sortOrder: sortRaw is int ? sortRaw : int.tryParse('$sortRaw') ?? 0,
    );
  }

  /// Maps a list of category rows, skipping id-less entries.
  static List<AdminCategory> categoriesFromRows(List<dynamic> rows) => rows
      .whereType<Map<String, dynamic>>()
      .where((row) {
        final id = optString(row, 'id');
        return id != null && id.isNotEmpty;
      })
      .map(categoryFromRow)
      .toList();

  /// Customer display name: joined `profiles.full_name`, falling back to
  /// a denormalized `customer_name` column; mistyped values are ignored.
  static String? _customerName(Map<String, dynamic> row) {
    final profiles = row['profiles'];
    final fromJoin = profiles is Map ? optString(profiles, 'full_name') : null;
    return fromJoin ?? optString(row, 'customer_name');
  }

  /// Customer profile id from the joined `profiles` row. The queue query
  /// doesn't select it; the detail query does, and the tier control needs
  /// it to address the admin RPC.
  static String? _customerId(Map<String, dynamic> row) {
    final profiles = row['profiles'];
    final id = profiles is Map ? optString(profiles, 'id') : null;
    return (id == null || id.isEmpty) ? null : id;
  }

  /// Membership tier of the joined profile. Only 'premium' is treated as
  /// meaningful: anything else (null, 'standard', unknown value) reads as
  /// standard, matching [Profile]'s tolerant decoding.
  static String _customerTier(Map<String, dynamic> row) {
    final profiles = row['profiles'];
    final raw = profiles is Map ? optString(profiles, 'membership_tier') : null;
    return raw == 'premium' ? 'premium' : 'standard';
  }

  /// Maps one `admin_list_instapay_proofs` RPC row, or null when the row
  /// cannot be reviewed.
  ///
  /// A row without a proof id cannot be approved/rejected, and a row without
  /// an order id, total or timestamp would render a lying card (zero total,
  /// epoch date). Those are skipped instead of failing the whole queue —
  /// the same fail-soft contract as the pending-review and customer reads.
  /// [Money] forbids negative minor units, so a negative total is malformed.
  static InstapayProof? instapayProofFromRow(Map<String, dynamic> row) {
    final proofId = safeString(row, 'proof_id');
    final orderId = safeString(row, 'order_id');
    final totalMinor = optInt(row, 'order_total');
    final createdAt = safeDateTime(row, 'created_at');
    if (proofId.isEmpty ||
        orderId.isEmpty ||
        totalMinor == null ||
        totalMinor < 0 ||
        createdAt == null) {
      return null;
    }
    final customerName = safeString(row, 'customer_name').trim();
    final reference = optString(row, 'reference')?.trim();
    return InstapayProof(
      proofId: proofId,
      paymentId: safeString(row, 'payment_id'),
      orderId: orderId,
      total: Money(totalMinor),
      // The queue must always name a payer; a blank profile name falls back
      // to the order handle the admin can recognise from the orders screen.
      customerName:
          customerName.isEmpty ? shortInstapayOrderId(orderId) : customerName,
      reference: reference == null || reference.isEmpty ? null : reference,
      storagePath: safeString(row, 'storage_path').trim(),
      createdAt: createdAt,
    );
  }

  /// Maps one `paymob_refund_reviews` row (migration 098, returned by
  /// `list_paymob_refund_reviews` as SETOF the table).
  ///
  /// A row without an id, a legible amount, a reason or a timestamp
  /// would render a lying card (zero amount, epoch date, blank why),
  /// so it is skipped instead of failing the whole queue — the same
  /// fail-soft contract as the InstaPay queue. [Money] forbids
  /// negative minor units, so a negative amount is malformed.
  /// `order_id`/`payment_id` may be null in the DB (ON DELETE SET
  /// NULL): the review is still actionable, it just has no order to
  /// open, so they stay nullable here.
  static PaymobRefundReview? paymobRefundReviewFromRow(
      Map<String, dynamic> row) {
    final id = safeString(row, 'id');
    final amountMinor = optInt(row, 'amount_cents');
    final reason = safeString(row, 'reason').trim();
    final createdAt = safeDateTime(row, 'created_at');
    if (id.isEmpty ||
        amountMinor == null ||
        amountMinor < 0 ||
        reason.isEmpty ||
        createdAt == null) {
      return null;
    }
    final currency = safeString(row, 'currency').trim();
    final orderId = optString(row, 'order_id')?.trim();
    final paymentId = optString(row, 'payment_id')?.trim();
    return PaymobRefundReview(
      id: id,
      paymobTxnId: safeString(row, 'paymob_txn_id').trim(),
      paymobOrderId: _nonBlank(optString(row, 'paymob_order_id')),
      paymentId: paymentId == null || paymentId.isEmpty ? null : paymentId,
      orderId: orderId == null || orderId.isEmpty ? null : orderId,
      amount: Money(amountMinor),
      currency: currency.isEmpty ? 'EGP' : currency,
      reason: reason,
      createdAt: createdAt,
    );
  }

  static String? _nonBlank(String? value) =>
      (value == null || value.trim().isEmpty) ? null : value;
}
