import '../../generated/l10n/app_localizations.dart';

/// The one place a stored category name becomes shopper-visible copy.
///
/// Why this exists: category names are DATA (`categories.name`, the
/// English defaults in `defaultCatalogCategories`), not ARB keys — the
/// chips, cards, filter sheet and PDP eyebrow used to render them
/// verbatim, so an Arabic session read English category names inside
/// fully localized chrome, including the brief flash of the English
/// defaults before the server list lands (P2-12/P2-61, owner decision
/// 2026-12-10). Mirrors `catalogColorLabel`: one mapping, ARB-backed,
/// stored English names stay canonical for filtering, and unknown/new
/// DB values pass through untranslated instead of disappearing.
///
/// Lives in shared/l10n (like `money_copy`) because the shared stitch
/// chips/cards render category names too — shared must not import
/// feature presentation to localize a label.
String catalogCategoryLabel(AppLocalizations l, String category) =>
    switch (category.trim().toLowerCase()) {
      'all' => l.categoryAll,
      'silk' => l.categorySilk,
      'cotton' => l.categoryCotton,
      'velvet' => l.categoryVelvet,
      'linen' => l.categoryLinen,
      'wool' => l.categoryWool,
      'chiffon' => l.categoryChiffon,
      'satin' => l.categorySatin,
      'denim' => l.categoryDenim,
      _ => category,
    };
