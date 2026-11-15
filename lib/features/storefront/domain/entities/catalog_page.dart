import 'package:equatable/equatable.dart';

import '../../../../core/entities/product.dart';

/// Keyset cursor for the catalog page query.
///
/// The repository carries only the sort value of the last row plus the
/// tie-breaker id; the server function chooses which value the active
/// sort uses. Null fields mean "first page".
final class CatalogCursor extends Equatable {
  const CatalogCursor({
    required this.id,
    this.name,
    this.priceMinorUnits,
    this.createdAt,
  });

  final String id;
  final String? name;
  final int? priceMinorUnits;
  final DateTime? createdAt;

  @override
  List<Object?> get props => [id, name, priceMinorUnits, createdAt];
}

/// One keyset page plus the cursor needed to request the next one.
final class CatalogPage extends Equatable {
  const CatalogPage({
    required this.products,
    required this.hasMore,
    this.nextCursor,
  });

  final List<Product> products;
  final bool hasMore;
  final CatalogCursor? nextCursor;

  @override
  List<Object?> get props => [products, hasMore, nextCursor];
}
