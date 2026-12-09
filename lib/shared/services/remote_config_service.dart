import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'logger.dart';

/// Key/value source for [RemoteConfigService] (feature-batch §13).
abstract interface class RemoteConfigFetcher {
  /// Returns the full config map, or throws — the service owns
  /// deciding what a failure means.
  Future<Map<String, String>> fetch();
}

/// Supabase `app_config` key/value table (proposal 052b).
final class SupabaseRemoteConfigFetcher implements RemoteConfigFetcher {
  /// Audit P1 (2026-09-19): the client is required — resolved at the
  /// composition root, never pulled from the global.
  SupabaseRemoteConfigFetcher({required SupabaseClient client})
      : _client = client;

  final SupabaseClient _client;

  @override
  Future<Map<String, String>> fetch() async {
    final rows = await _client.from('app_config').select('key, value');
    // `rows` is statically List via the typed Postgrest builder.
    final out = <String, String>{};
    for (final row in rows.whereType<Map>()) {
      final k = row['key'];
      final v = row['value'];
      if (k is String && v is String) out[k] = v;
    }
    return out;
  }
}

/// Typed remote config with defaults + a 10-minute TTL cache
/// (feature-batch §13). Every read degrades to the default when the
/// backend is unreachable — the app must never boot-block on config.
class RemoteConfigService {
  /// Audit P1 (2026-09-19): [fetcher] is required — the composition root
  /// injects the [SupabaseRemoteConfigFetcher]; a hidden default would
  /// silently re-bind to the global Supabase client in tests.
  RemoteConfigService({
    required RemoteConfigFetcher fetcher,
    Duration ttl = const Duration(minutes: 10),
    Future<String?> Function()? versionProvider,
  })  : _fetcher = fetcher,
        _ttl = ttl,
        _versionProvider = versionProvider ?? _defaultVersionProvider;

  static Future<String?> _defaultVersionProvider() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return info.version;
    } on Exception catch (e) {
      // Logged: a null version silently disables the forced-update gate
      // in [updateRequired] (Batch 2 polish).
      Log.w('app version lookup failed; update gate disabled.', error: e);
      return null;
    }
  }

  final RemoteConfigFetcher _fetcher;
  final Duration _ttl;
  final Future<String?> Function() _versionProvider;

  Map<String, String> _cache = const {};
  DateTime? _fetchedAt;
  bool? _maintenanceMode;
  bool? _updateRequired;

  /// Raw fetched values as an unmodifiable snapshot of the last
  /// successful fetch (empty until the first [refresh] lands).
  /// Feature layers parse their own typed views from this map — e.g.
  /// the server checkout capabilities resolved by
  /// `ServerCheckoutCapabilities.fromConfigValues` (P1-18) — so this
  /// shared service stays free of feature-domain types. A failed
  /// fetch keeps the previous snapshot, never a partial one.
  Map<String, String> get values => Map.unmodifiable(_cache);

  static const keyMaintenanceMode = 'maintenance_mode';
  static const keyMinSupportedVersion = 'min_supported_version';

  /// Refreshes the cache when stale. Failures keep the last values
  /// (or defaults) and are swallowed — config is advisory.
  Future<void> refresh({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _fetchedAt != null && now.difference(_fetchedAt!) < _ttl) {
      return;
    }
    try {
      _cache = await _fetcher.fetch();
      _fetchedAt = now;
      _maintenanceMode = null; // invalidate typed reads
      _updateRequired = null;
    } on Exception catch (e, st) {
      Log.w('remote config fetch failed.', error: e);
      Log.d(st.toString());
    }
  }

  bool get maintenanceMode {
    _maintenanceMode ??= _cache[keyMaintenanceMode]?.toLowerCase() == 'true';
    return _maintenanceMode!;
  }

  /// True when the running app version is older than the configured
  /// minimum (pure semver-ish numeric compare, non-numeric → older).
  Future<bool> updateRequired() async {
    if (_updateRequired != null) return _updateRequired!;
    final min = _cache[keyMinSupportedVersion];
    if (min == null || min.isEmpty) return false;
    final version = await _versionProvider();
    if (version == null) return false;
    _updateRequired = versionOlderThan(version, min);
    return _updateRequired!;
  }

  /// Pure comparison: dots-separated numeric segments; a missing
  /// segment counts as 0; any non-numeric segment treats the version
  /// as older (conservative forced-update default).
  static bool versionOlderThan(String version, String minimum) {
    final a = version.split('.');
    final b = minimum.split('.');
    final n = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      final av = int.tryParse(i < a.length ? a[i] : '0');
      final bv = int.tryParse(i < b.length ? b[i] : '0');
      if (av == null || bv == null) return true;
      if (av != bv) return av < bv;
    }
    return false;
  }
}
