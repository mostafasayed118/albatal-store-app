# Admin Cubit Inventory (MW-4) — Task 0

Read-only inventory. No production code changed in this commit. Verified by
searching every `lib/features/**/presentation/pages/*.dart` for `setState(`
AND repository/data references, then reading each candidate in full.

## Confirmed candidates

| # | Page file | Loads / mutates | Repository | Manual `setState` state | Existing tests | Proposed cubit → state shape |
|---|---|---|---|---|---|---|
| 1 | `admin_categories_page.dart` | `getAllCategories` (read-only) | `AdminRepository` | `_categories`, `_loading`, `_error`, `_errorCode` (3 `setState`) | `admin_catalog_pages_test.dart`, `admin_catalog_page_branches_test.dart` | `AdminCategoriesCubit` → `AdminCategoriesState { status(initial/loading/ready/error), categories, errorMessage, errorCode }` |
| 2 | `admin_products_page.dart` | `getAllProducts` (read-only; refresh after edit/new returns `true`) | `AdminRepository` | `_products`, `_loading`, `_error`, `_errorCode` (3 `setState`) | `admin_catalog_pages_test.dart`, `admin_catalog_navigation_test.dart` | `AdminProductsCubit` → `AdminProductsState { status, products, errorMessage, errorCode }` |
| 3 | `admin_image_manager_page.dart` | `getProductImagePaths`, `adminSetProductImages` (+ upload via image service), delete/reorder | `AdminRepository` | `_paths`, `_loading`, `_error`, `_errorCode`, `_uploading`, serialized `_mutationQueue` (7 `setState`) | `admin_image_manager_branches_test.dart`, `admin_image_upload_flow_test.dart` | `AdminImagesCubit` → `AdminImagesState { status, paths, uploading, errorMessage, errorCode }`; cubit serializes mutations internally |
| 4 | `admin_variant_editor_page.dart` | `getVariants`, `adminUpsertVariant`, delete (via dialog) | `AdminRepository` | `_variants`, `_loading`, `_error`, `_errorCode` (3 `setState`) | `admin_variant_editor_branches_test.dart` | `AdminVariantsCubit` → `AdminVariantsState { status, variants, errorMessage, errorCode }` |
| 5 | `admin_product_edit_page.dart` | product fetch for edit, category fetch, `adminUpsertProduct` | `AdminRepository` | `_categories`, `_loadingCategories`, `_loadingProduct`, `_submitting`, `_selectedCategoryId` (9 `setState`; controllers + switches stay local) | `admin_product_edit_branches_test.dart`, `product_edit_form_test.dart`, `product_edit_loaders_test.dart` | `AdminProductEditCubit` → `AdminProductEditState { status, categories, selectedCategoryId, loadingProduct, submitting, errorMessage, errorCode }` |

## Audit items verified as already resolved

| Audit reference | Actual state |
|---|---|
| `admin_instapay_reviews_page.dart:436` | **Already cubit-based** (`AdminInstapayCubit`, `BlocProvider.value`). No refactor needed — the audit entry is stale. |
| `admin_catalog_page.dart` | `StatelessWidget`; no `setState` and no CRUD. One guarded `isCurrentUserAdmin()` call for navigation, resolved via the composition root. Recorded as `KNOWN-VIOLATION` candidate for the guardrail allowlist (a read, not business state). |

## Style decision (OWNER DECISION)

The existing admin cubits define the state class **in the same file** as the
cubit (`admin_coupons_cubit.dart`, `admin_customers_cubit.dart`,
`admin_cubit.dart`) using a `Status` enum + `Equatable` + `copyWith`. The brief
also names `<feature>_state.dart`; creating separate state files would invent
a style the repo does not use. **Decision:** follow the repo's single-file
status-enum style, one cubit per page/feature, never grow `AdminCubit`.

## Refactor order (lowest risk first)

1. `AdminCategoriesCubit` — read-only, no side effects.
2. `AdminProductsCubit` — read-only + refresh-after-pop.
3. `AdminImagesCubit` — writes with an existing serialized-mutation guard.
4. `AdminVariantsCubit` — writes + dialog-driven mutations.
5. `AdminProductEditCubit` — form + dual loads + double-tap guard.

One commit per page. Behavior-preserving: dialogs, snackbars, validation,
optimistic/non-optimistic updates, pop-after-save, double-tap protection and
stale-response handling are reproduced exactly.
