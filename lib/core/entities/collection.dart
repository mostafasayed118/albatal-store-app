import 'package:equatable/equatable.dart';

import 'product.dart';

/// A curated, shopper-facing group of products (migration 092).
///
/// [isActive] is the publish flag: the storefront only ever reads active
/// collections, while the admin console lists both so a hidden set can
/// be edited or re-published.
final class Collection extends Equatable {
  const Collection({
    required this.id,
    required this.name,
    required this.slug,
    required this.sortOrder,
    this.isActive = true,
    this.description,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String slug;
  final int sortOrder;
  final bool isActive;
  final String? description;
  final String? imageUrl;

  Collection copyWith({bool? isActive}) => Collection(
        id: id,
        name: name,
        slug: slug,
        sortOrder: sortOrder,
        isActive: isActive ?? this.isActive,
        description: description,
        imageUrl: imageUrl,
      );

  @override
  List<Object?> get props =>
      [id, name, slug, sortOrder, isActive, description, imageUrl];
}

/// A collection and its ordered member products.
final class CollectionDetail extends Equatable {
  const CollectionDetail({
    required this.collection,
    this.products = const [],
  });

  final Collection collection;
  final List<Product> products;

  @override
  List<Object?> get props => [collection, products];
}
