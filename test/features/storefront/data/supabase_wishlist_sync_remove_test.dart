import 'dart:async';

import 'package:al_batal_elite/features/storefront/data/supabase_wishlist_sync_remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _WishlistQuery extends Fake implements SupabaseQueryBuilder {
  _WishlistQuery(this.filter);

  final _WishlistFilter filter;

  @override
  PostgrestFilterBuilder<PostgrestList> delete() => filter;
}

class _WishlistFilter extends Fake
    implements PostgrestFilterBuilder<PostgrestList> {
  _WishlistFilter(this.removed);

  final List<String> removed;

  @override
  PostgrestFilterBuilder<PostgrestList> inFilter(
    String column,
    List<dynamic> values,
  ) {
    removed
      ..clear()
      ..addAll(values.cast<String>());
    return this;
  }

  @override
  Future<R> then<R>(
    FutureOr<R> Function(PostgrestList value) onValue, {
    Function? onError,
  }) =>
      Future.value(<Map<String, dynamic>>[]).then(onValue, onError: onError);
}

void main() {
  test('removeWishlist deletes exactly the removed ids', () async {
    final client = _MockClient();
    final removed = <String>[];
    when(() => client.from('wishlists'))
        .thenAnswer((_) => _WishlistQuery(_WishlistFilter(removed)));
    final remote = SupabaseWishlistSyncRemote(client: client);

    await remote.removeWishlist({'p1', 'p2'});

    expect(removed, containsAll(['p1', 'p2']));
  });

  test('removeWishlist skips the network for an empty set', () async {
    final client = _MockClient();
    final remote = SupabaseWishlistSyncRemote(client: client);

    await remote.removeWishlist(const {});

    verifyNever(() => client.from(any()));
  });
}
