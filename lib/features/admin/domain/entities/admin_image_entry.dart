/// One `product_images` row as the admin image manager needs it.
///
/// The storefront only ever needed the path; the image manager also
/// prefills the alt editor, so the read carries both.
final class AdminImageEntry {
  const AdminImageEntry({required this.path, this.alt});

  /// `product_images.storage_path` — also the stable identity the
  /// manager uses for reorder/delete (ids are generated on every save).
  final String path;

  /// `product_images.alt_text`; null means "no caption set".
  final String? alt;
}
