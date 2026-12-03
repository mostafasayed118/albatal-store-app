import 'package:equatable/equatable.dart';

/// A customer product review (feature-batch §9).
final class ProductReview extends Equatable {
  const ProductReview({
    required this.id,
    required this.productId,
    required this.authorName,
    required this.rating,
    required this.text,
    required this.createdAt,
    this.photoUrl,
    this.adminReply,
    this.repliedAt,
  });

  final String id;
  final String productId;

  /// Display name from the author's profile (never an email).
  final String authorName;
  final int rating; // 1..5
  final String text;
  final DateTime createdAt;

  /// Public URL of the approved customer photo, when present.
  final String? photoUrl;

  /// The shop's public reply, when the admin wrote one (migration 091).
  final String? adminReply;

  /// When [adminReply] was last written.
  final DateTime? repliedAt;

  @override
  List<Object?> get props => [
        id,
        productId,
        authorName,
        rating,
        text,
        createdAt,
        photoUrl,
        adminReply,
        repliedAt,
      ];
}
