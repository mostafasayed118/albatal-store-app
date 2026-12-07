import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../shared/services/logger.dart';
import '../../../core/utils/safe_parse.dart';
import '../domain/entities/address.dart';
import '../domain/repositories/address_sync_remote.dart';

/// [AddressSyncRemote] over `addresses` (migration 095 adds `phone`).
///
/// Before the migration is applied every call throws the Postgrest
/// "column does not exist" error and the decorator keeps the local
/// address book working.
///
/// The response decoder is a top-level pure function so the wire shape
/// is unit-testable without a Supabase stub.
final class SupabaseAddressSyncRemote implements AddressSyncRemote {
  SupabaseAddressSyncRemote({required SupabaseClient client})
      : _client = client;

  final SupabaseClient _client;

  String? get _userId => _client.auth.currentUser?.id;

  @override
  Future<List<Address>> pullAddresses() async {
    final userId = _userId;
    if (userId == null) return const [];
    final rows = await _client
        .from('addresses')
        .select(
            'id, recipient, line, city, country, phone, is_default')
        .eq('user_id', userId);
    return parseAddressRows(rows);
  }

  @override
  Future<void> pushAddresses(List<Address> addresses) async {
    final userId = _userId;
    if (userId == null) return;
    if (addresses.isNotEmpty) {
      await _client.from('addresses').upsert([
        for (final a in addresses)
          {
            'id': a.id,
            'user_id': userId,
            'recipient': a.recipient,
            'line': a.line,
            'city': a.city,
            'country': a.country,
            'phone': a.phone,
            'is_default': a.isDefault,
          },
      ]);
    }
    // Delete server rows the local book no longer has (one read, then
    // one delete) so a removed address cannot be resurrected on pull.
    final existing = await _client
        .from('addresses')
        .select('id')
        .eq('user_id', userId);
    final keep = {for (final a in addresses) a.id};
    final stale = <String>[];
    for (final row in existing) {
      final id = safeString(safeMap(row), 'id');
      if (id.isNotEmpty && !keep.contains(id)) stale.add(id);
    }
    if (stale.isNotEmpty) {
      await _client.from('addresses').delete().inFilter('id', stale);
    }
  }
}

/// Decodes `addresses` rows into [Address]es.
///
/// Rows with a missing/blank id are unusable and dropped; every other
/// field degrades to `''`/`false` (the same tolerance as the local
/// codec), so one tampered row never breaks the whole book.
List<Address> parseAddressRows(dynamic response) {
  if (response is! List) {
    Log.w('address sync returned unexpected shape; ignoring.');
    return const [];
  }
  final addresses = <Address>[];
  for (final entry in response) {
    final row = safeMap(entry);
    if (row.isEmpty) continue;
    final id = safeString(row, 'id');
    if (id.isEmpty) continue;
    addresses.add(Address(
      id: id,
      recipient: safeString(row, 'recipient'),
      line: safeString(row, 'line'),
      city: safeString(row, 'city'),
      country: safeString(row, 'country'),
      phone: safeString(row, 'phone'),
      isDefault: safeBool(row, 'is_default'),
    ));
  }
  return addresses;
}
