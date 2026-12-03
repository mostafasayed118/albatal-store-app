import 'package:al_batal_elite/generated/l10n/app_localizations_ar.dart';
import 'package:al_batal_elite/generated/l10n/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

/// Audit 2026-09-19, sweep part 34 (Tier 3): the admin console used to hardcode
/// English in-code ("Admin-only, intentionally unlocalized, no ARB keys"). The
/// owner reversed that convention, so every string on those surfaces is now an
/// ARB key — and this table is the contract for the copy.
///
/// Failure directions are pinned separately, as in the Tier-1 pin: a missing
/// mapping leaks English, and an untranslated key would pass a mere "non-empty"
/// check. The Arabic assertion is therefore **difference**, not presence.
void main() {
  final en = AppLocalizationsEn();
  final ar = AppLocalizationsAr();

  // (key, English getter, Arabic getter, expected English copy)
  final cases = <(String, String, String, String)>[
    ('salesDashboard', en.salesDashboard, ar.salesDashboard, 'Sales Dashboard'),
    (
      'salesDashboardSubtitle',
      en.salesDashboardSubtitle,
      ar.salesDashboardSubtitle,
      'Revenue, best sellers, low stock'
    ),
    (
      'adminAccessCheckFailed',
      en.adminAccessCheckFailed,
      ar.adminAccessCheckFailed,
      'Unable to verify admin access. Please try again.'
    ),
    (
      'adminNoCategories',
      en.adminNoCategories,
      ar.adminNoCategories,
      'No categories yet'
    ),
    (
      'adminNoCategoriesBody',
      en.adminNoCategoriesBody,
      ar.adminNoCategoriesBody,
      'Categories are created in the database; the storefront needs at least one.'
    ),
    ('inactive', en.inactive, ar.inactive, 'Inactive'),
    (
      'adminImagesUpdated',
      en.adminImagesUpdated,
      ar.adminImagesUpdated,
      'Images updated'
    ),
    (
      'adminImageFileEmpty',
      en.adminImageFileEmpty,
      ar.adminImageFileEmpty,
      'Selected file is empty.'
    ),
    (
      'adminImageUnsupportedFormat',
      en.adminImageUnsupportedFormat,
      ar.adminImageUnsupportedFormat,
      'Unsupported format. Use JPG, PNG, or WebP.'
    ),
    (
      'adminImageTooLarge',
      en.adminImageTooLarge,
      ar.adminImageTooLarge,
      'Image is too large after compression.'
    ),
    (
      'adminImageUploaded',
      en.adminImageUploaded,
      ar.adminImageUploaded,
      'Image uploaded'
    ),
    (
      'adminImageUploadFailed',
      en.adminImageUploadFailed,
      ar.adminImageUploadFailed,
      'Upload failed. Please try again.'
    ),
    (
      'adminDeleteImageTitle',
      en.adminDeleteImageTitle,
      ar.adminDeleteImageTitle,
      'Delete image?'
    ),
    (
      'adminDeleteImageBody',
      en.adminDeleteImageBody,
      ar.adminDeleteImageBody,
      'This removes the image from the product gallery on the store.'
    ),
    (
      'adminImagesLoadFailed',
      en.adminImagesLoadFailed,
      ar.adminImagesLoadFailed,
      'Could not load images'
    ),
    (
      'adminImagePrimary',
      en.adminImagePrimary,
      ar.adminImagePrimary,
      'Primary'
    ),
    (
      'adminImageSetPrimary',
      en.adminImageSetPrimary,
      ar.adminImageSetPrimary,
      'Set as primary'
    ),
    (
      'adminImageAltTitle',
      en.adminImageAltTitle,
      ar.adminImageAltTitle,
      'Alt text'
    ),
    (
      'adminImageAltHint',
      en.adminImageAltHint,
      ar.adminImageAltHint,
      'Describe the image for screen readers'
    ),
    (
      'adminUploadImage',
      en.adminUploadImage,
      ar.adminUploadImage,
      'Upload Image'
    ),
    ('adminNoImages', en.adminNoImages, ar.adminNoImages, 'No images yet'),
    (
      'adminNoImagesBody',
      en.adminNoImagesBody,
      ar.adminNoImagesBody,
      'Upload the first image so the product has a gallery on the store.'
    ),
    (
      'adminProductNotFound',
      en.adminProductNotFound,
      ar.adminProductNotFound,
      'Product not found'
    ),
    (
      'adminSelectCategory',
      en.adminSelectCategory,
      ar.adminSelectCategory,
      'Please select a category'
    ),
    (
      'adminInvalidPrice',
      en.adminInvalidPrice,
      ar.adminInvalidPrice,
      'Invalid price'
    ),
    (
      'adminPriceNegative',
      en.adminPriceNegative,
      ar.adminPriceNegative,
      'Price cannot be negative'
    ),
    (
      'adminProductCreated',
      en.adminProductCreated,
      ar.adminProductCreated,
      'Product created'
    ),
    (
      'adminProductUpdated',
      en.adminProductUpdated,
      ar.adminProductUpdated,
      'Product updated'
    ),
    ('adminNewProduct', en.adminNewProduct, ar.adminNewProduct, 'New Product'),
    (
      'adminEditProduct',
      en.adminEditProduct,
      ar.adminEditProduct,
      'Edit Product'
    ),
    ('adminNameField', en.adminNameField, ar.adminNameField, 'Name'),
    ('adminSlugField', en.adminSlugField, ar.adminSlugField, 'Slug'),
    (
      'adminRequiredField',
      en.adminRequiredField,
      ar.adminRequiredField,
      'Required'
    ),
    (
      'adminBasePrice',
      en.adminBasePrice,
      ar.adminBasePrice,
      'Base Price (EGP)'
    ),
    (
      'adminInvalidNumber',
      en.adminInvalidNumber,
      ar.adminInvalidNumber,
      'Invalid number'
    ),
    ('adminWidthCm', en.adminWidthCm, ar.adminWidthCm, 'Width (cm)'),
    ('adminWeightGsm', en.adminWeightGsm, ar.adminWeightGsm, 'Weight (GSM)'),
    (
      'adminSellByLength',
      en.adminSellByLength,
      ar.adminSellByLength,
      'Sell by length (per meter)'
    ),
    (
      'adminSellByLengthHint',
      en.adminSellByLengthHint,
      ar.adminSellByLengthHint,
      'Shoppers pick a custom cut length in 0.5 m steps'
    ),
    (
      'adminMinCutMeters',
      en.adminMinCutMeters,
      ar.adminMinCutMeters,
      'Minimum cut (meters)'
    ),
    (
      'adminCreateProduct',
      en.adminCreateProduct,
      ar.adminCreateProduct,
      'Create Product'
    ),
    (
      'adminUpdateProduct',
      en.adminUpdateProduct,
      ar.adminUpdateProduct,
      'Update Product'
    ),
    (
      'adminNoProducts',
      en.adminNoProducts,
      ar.adminNoProducts,
      'No products yet'
    ),
    (
      'adminNoProductsBody',
      en.adminNoProductsBody,
      ar.adminNoProductsBody,
      'Create the first product so the storefront has something to sell.'
    ),
    (
      'adminImagesTooltip',
      en.adminImagesTooltip,
      ar.adminImagesTooltip,
      'Images'
    ),
    ('adminReload', en.adminReload, ar.adminReload, 'Reload'),
    (
      'adminSalesLoadFailed',
      en.adminSalesLoadFailed,
      ar.adminSalesLoadFailed,
      'Could not load sales'
    ),
    (
      'adminSalesLoadFailedBody',
      en.adminSalesLoadFailedBody,
      ar.adminSalesLoadFailedBody,
      'Failed to load sales data.'
    ),
    (
      'adminNoSalesData',
      en.adminNoSalesData,
      ar.adminNoSalesData,
      'No sales data available.'
    ),
    ('adminAddVariant', en.adminAddVariant, ar.adminAddVariant, 'Add Variant'),
    (
      'adminEditVariant',
      en.adminEditVariant,
      ar.adminEditVariant,
      'Edit Variant'
    ),
    ('adminSizeField', en.adminSizeField, ar.adminSizeField, 'Size'),
    ('adminStockField', en.adminStockField, ar.adminStockField, 'Stock'),
    (
      'adminPriceOverrideOptional',
      en.adminPriceOverrideOptional,
      ar.adminPriceOverrideOptional,
      'Price Override (optional)'
    ),
    (
      'adminSizeColorRequired',
      en.adminSizeColorRequired,
      ar.adminSizeColorRequired,
      'Size and color are required'
    ),
    (
      'adminInvalidStock',
      en.adminInvalidStock,
      ar.adminInvalidStock,
      'Invalid stock'
    ),
    (
      'adminInvalidPriceOverride',
      en.adminInvalidPriceOverride,
      ar.adminInvalidPriceOverride,
      'Invalid price override'
    ),
    (
      'adminPriceOverrideNegative',
      en.adminPriceOverrideNegative,
      ar.adminPriceOverrideNegative,
      'Price override cannot be negative'
    ),
    (
      'adminVariantSaved',
      en.adminVariantSaved,
      ar.adminVariantSaved,
      'Variant saved'
    ),
    (
      'adminNoVariants',
      en.adminNoVariants,
      ar.adminNoVariants,
      'No variants yet'
    ),
    (
      'adminVariantStock',
      en.adminVariantStock(3),
      ar.adminVariantStock(3),
      'Stock: 3'
    ),
    (
      'adminVariantOverride',
      en.adminVariantOverride('120'),
      ar.adminVariantOverride('120'),
      'Override: 120'
    ),
    (
      'adminLowStockTitle',
      en.adminLowStockTitle(5),
      ar.adminLowStockTitle(5),
      'Low stock (≤ 5)'
    ),
    (
      'adminLowStockEmpty',
      en.adminLowStockEmpty,
      ar.adminLowStockEmpty,
      'Nothing below the threshold'
    ),
    ('adminStockLeft', en.adminStockLeft(2), ar.adminStockLeft(2), '2 left'),
    (
      'adminRevenueLastDays',
      en.adminRevenueLastDays(14),
      ar.adminRevenueLastDays(14),
      'Revenue — last 14 days'
    ),
    (
      'adminNoRevenueData',
      en.adminNoRevenueData,
      ar.adminNoRevenueData,
      'No revenue data'
    ),
    (
      'adminOrdersByStatus',
      en.adminOrdersByStatus,
      ar.adminOrdersByStatus,
      'Orders by status'
    ),
    (
      'adminNoOrdersInWindow',
      en.adminNoOrdersInWindow,
      ar.adminNoOrdersInWindow,
      'No orders in this window'
    ),
    (
      'adminBestSellers',
      en.adminBestSellers,
      ar.adminBestSellers,
      'Best sellers — units sold'
    ),
    (
      'adminNoSalesInWindow',
      en.adminNoSalesInWindow,
      ar.adminNoSalesInWindow,
      'No sales in this window'
    ),
    ('adminUnitsShort', en.adminUnitsShort(4), ar.adminUnitsShort(4), '4 u'),
    (
      'adminInstapayTitle',
      en.adminInstapayTitle,
      ar.adminInstapayTitle,
      'InstaPay payments'
    ),
    (
      'adminInstapaySubtitle',
      en.adminInstapaySubtitle,
      ar.adminInstapaySubtitle,
      'Review submitted transfer proofs, then approve or reject them.'
    ),
    (
      'adminInstapayEmpty',
      en.adminInstapayEmpty,
      ar.adminInstapayEmpty,
      'No InstaPay payments waiting for review'
    ),
    (
      'adminInstapayApprove',
      en.adminInstapayApprove,
      ar.adminInstapayApprove,
      'Approve'
    ),
    (
      'adminInstapayReject',
      en.adminInstapayReject,
      ar.adminInstapayReject,
      'Reject'
    ),
    (
      'adminInstapayReference',
      en.adminInstapayReference,
      ar.adminInstapayReference,
      'Transfer reference'
    ),
    (
      'adminInstapayOrder',
      en.adminInstapayOrder,
      ar.adminInstapayOrder,
      'Order'
    ),
    (
      'adminInstapayCustomer',
      en.adminInstapayCustomer,
      ar.adminInstapayCustomer,
      'Customer'
    ),
    (
      'adminInstapaySubmittedAt',
      en.adminInstapaySubmittedAt,
      ar.adminInstapaySubmittedAt,
      'Submitted'
    ),
    (
      'adminInstapayNote',
      en.adminInstapayNote,
      ar.adminInstapayNote,
      'Reviewer note (optional)'
    ),
    (
      'adminInstapayConfirmApprove',
      en.adminInstapayConfirmApprove,
      ar.adminInstapayConfirmApprove,
      'Approve this payment and mark the order as paid?'
    ),
    (
      'adminInstapayConfirmReject',
      en.adminInstapayConfirmReject,
      ar.adminInstapayConfirmReject,
      'Reject this payment proof? The customer will be asked to submit it again.'
    ),
    (
      'adminInstapayApproved',
      en.adminInstapayApproved,
      ar.adminInstapayApproved,
      'Payment approved'
    ),
    (
      'adminInstapayRejected',
      en.adminInstapayRejected,
      ar.adminInstapayRejected,
      'Payment proof rejected'
    ),
    (
      'adminInstapayProofMissing',
      en.adminInstapayProofMissing,
      ar.adminInstapayProofMissing,
      'This payment has no transfer proof attached.'
    ),
    (
      'adminInstapayLoadFailed',
      en.adminInstapayLoadFailed,
      ar.adminInstapayLoadFailed,
      'Could not load InstaPay payments'
    ),
    (
      'adminInstapayReviewFailed',
      en.adminInstapayReviewFailed,
      ar.adminInstapayReviewFailed,
      'Could not save the review. Please try again.'
    ),
    ('adminOcrScan', en.adminOcrScan, ar.adminOcrScan, 'Scan receipt'),
    (
      'adminOcrMatch',
      en.adminOcrMatch,
      ar.adminOcrMatch,
      'Amount matches the order total'
    ),
    (
      'adminOcrNoMatch',
      en.adminOcrNoMatch,
      ar.adminOcrNoMatch,
      'Amount does not match the order total'
    ),
    (
      'adminOcrAmount',
      en.adminOcrAmount,
      ar.adminOcrAmount,
      'Amount read from the receipt'
    ),
    (
      'adminOcrReference',
      en.adminOcrReference,
      ar.adminOcrReference,
      'Reference read from the receipt'
    ),
    (
      'adminFailureInstapayOcr',
      en.adminFailureInstapayOcr,
      ar.adminFailureInstapayOcr,
      'Could not scan the receipt. Please try again.'
    ),
    ('unknown', en.unknown, ar.unknown, 'Unknown'),
    ('pending', en.pending, ar.pending, 'Pending'),
    ('refunded', en.refunded, ar.refunded, 'Refunded'),
    (
      'reviewReplyTitle',
      en.reviewReplyTitle,
      ar.reviewReplyTitle,
      'Reply to review'
    ),
    (
      'reviewReplyHint',
      en.reviewReplyHint,
      ar.reviewReplyHint,
      'Write a reply (leave empty to remove it)'
    ),
    ('reviewReplySend', en.reviewReplySend, ar.reviewReplySend, 'Send reply'),
    ('reviewShopReply', en.reviewShopReply, ar.reviewShopReply, 'Shop reply'),
    (
      'adminCollections',
      en.adminCollections,
      ar.adminCollections,
      'Collections'
    ),
    (
      'adminCollectionsEmpty',
      en.adminCollectionsEmpty,
      ar.adminCollectionsEmpty,
      'No collections yet. Create one to group products on the storefront.'
    ),
    (
      'adminCollectionNew',
      en.adminCollectionNew,
      ar.adminCollectionNew,
      'New collection'
    ),
    (
      'adminCollectionEdit',
      en.adminCollectionEdit,
      ar.adminCollectionEdit,
      'Edit collection'
    ),
    (
      'adminCollectionName',
      en.adminCollectionName,
      ar.adminCollectionName,
      'Name'
    ),
    (
      'adminCollectionSlug',
      en.adminCollectionSlug,
      ar.adminCollectionSlug,
      'Slug'
    ),
    (
      'adminCollectionSlugHint',
      en.adminCollectionSlugHint,
      ar.adminCollectionSlugHint,
      'Leave blank to derive it from the name.'
    ),
    (
      'adminCollectionDescription',
      en.adminCollectionDescription,
      ar.adminCollectionDescription,
      'Description'
    ),
    (
      'adminCollectionImageUrl',
      en.adminCollectionImageUrl,
      ar.adminCollectionImageUrl,
      'Cover image URL'
    ),
    (
      'adminCollectionSortOrder',
      en.adminCollectionSortOrder,
      ar.adminCollectionSortOrder,
      'Sort order'
    ),
    (
      'adminCollectionPickProducts',
      en.adminCollectionPickProducts,
      ar.adminCollectionPickProducts,
      'Products'
    ),
  ];

  test('every admin key resolves to its exact English copy', () {
    for (final (key, actual, _, expected) in cases) {
      expect(actual, expected, reason: 'key $key');
    }
  });

  test('no admin key is left English in Arabic', () {
    for (final (key, english, arabic, _) in cases) {
      expect(arabic, isNotEmpty, reason: 'key $key is empty in Arabic');
      expect(arabic, isNot(english),
          reason: 'key $key is still English in Arabic');
    }
  });

  test('the placeholder and plural keys interpolate', () {
    expect(en.adminVariantStock(3), 'Stock: 3');
    expect(en.adminVariantOverride('120'), 'Override: 120');
    expect(en.adminLowStockTitle(5), 'Low stock (≤ 5)');
    expect(en.adminStockLeft(1), '1 left');
    expect(en.adminStockLeft(2), '2 left');
    expect(en.adminRevenueLastDays(14), 'Revenue — last 14 days');
    expect(en.adminUnitsShort(1), '1 u');
    expect(en.adminUnitsShort(4), '4 u');
    // Arabic must interpolate the same numbers, not drop them.
    expect(ar.adminVariantStock(3), contains('3'));
    expect(ar.adminLowStockTitle(5), contains('5'));
    expect(ar.adminRevenueLastDays(14), contains('14'));
  });
}
