import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/api_endpoints.dart';
import '../../core/storage/preferences.dart';

enum ConfigOrigin {
  remote,
  cached,
  bundled;

  String get label => switch (this) {
        ConfigOrigin.remote => 'REMOTE',
        ConfigOrigin.cached => 'CACHED',
        ConfigOrigin.bundled => 'BUNDLED',
      };
}

/// One provider entry in `providers.json`.
class ProviderSpec {
  const ProviderSpec({
    required this.id,
    required this.type,
    required this.name,
    this.priority = 100,
    this.enabled = true,
    this.params = const {},
  });

  /// Unique id, e.g. `demo-mux`.
  final String id;

  /// Implementation to instantiate: `miruro`, `template` or `demo`.
  final String type;

  /// Short uppercase label shown in the player, e.g. `DEMO·MUX`.
  final String name;

  /// Lower runs first and wins ties.
  final int priority;
  final bool enabled;
  final Map<String, dynamic> params;

  factory ProviderSpec.fromJson(Map<String, dynamic> j) {
    final id = (j['id'] as String?)?.trim();
    final type = (j['type'] as String?)?.trim();
    if (id == null || id.isEmpty || type == null || type.isEmpty) {
      throw const FormatException('provider needs "id" and "type"');
    }
    return ProviderSpec(
      id: id,
      type: type,
      name: ((j['name'] as String?) ?? id).toUpperCase(),
      priority: (j['priority'] as num?)?.toInt() ?? 100,
      enabled: (j['enabled'] as bool?) ?? true,
      params: (j['params'] as Map?)?.cast<String, dynamic>() ?? const {},
    );
  }
}

class ProviderConfig {
  const ProviderConfig({
    required this.version,
    required this.providers,
    required this.origin,
    this.updated,
    this.stallTimeoutSeconds = 5,
    this.fingerprint,
  });

  final int version;
  final String? updated;
  final List<ProviderSpec> providers;
  final ConfigOrigin origin;

  /// Seconds without progress before the player silently switches source.
  final int stallTimeoutSeconds;

  /// Identifies the exact rules text, so re-applying an unchanged config
  /// (cached vs. remote copy) can be skipped.
  final int? fingerprint;

  ProviderConfig withOrigin(ConfigOrigin o) => ProviderConfig(
        version: version,
        providers: providers,
        origin: o,
        updated: updated,
        stallTimeoutSeconds: stallTimeoutSeconds,
        fingerprint: fingerprint,
      );

  static ProviderConfig parse(String raw, ConfigOrigin origin) {
    final json = jsonDecode(raw);
    if (json is! Map) throw const FormatException('provider config must be an object');
    final list = json['providers'];
    if (list is! List) throw const FormatException('"providers" must be a list');
    final specs = <ProviderSpec>[];
    for (final p in list) {
      if (p is Map) {
        try {
          specs.add(ProviderSpec.fromJson(p.cast<String, dynamic>()));
        } on FormatException {
          // Skip malformed entries rather than rejecting the whole file.
        }
      }
    }
    final playback = (json['playback'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ProviderConfig(
      version: (json['version'] as num?)?.toInt() ?? 0,
      updated: json['updated'] as String?,
      providers: specs,
      origin: origin,
      stallTimeoutSeconds: ((playback['stallTimeoutSeconds'] as num?)?.toInt() ?? 5).clamp(2, 30).toInt(),
      fingerprint: raw.trim().hashCode,
    );
  }
}

/// Loads provider rules with stale-while-revalidate semantics:
/// cached or bundled config is used instantly, and the remote copy (a raw
/// GitHub URL by default) is fetched in the background and cached for the
/// next resolve.
class ProviderConfigLoader {
  ProviderConfigLoader({required Dio dio, required SharedPreferences prefs})
      : _dio = dio,
        _prefs = prefs;

  final Dio _dio;
  final SharedPreferences _prefs;
  ProviderConfig? _bundled;

  Future<ProviderConfig> _loadBundled() async => _bundled ??= ProviderConfig.parse(
        await rootBundle.loadString(ApiEndpoints.providerConfigAsset),
        ConfigOrigin.bundled,
      );

  /// The cached remote copy, unless it is older than the rules this build
  /// ships with (then the bundled config wins and the stale cache is dropped).
  Future<ProviderConfig> loadLocal() async {
    final bundled = await _loadBundled();
    final cached = _prefs.getString(PrefKeys.providerConfigCache);
    if (cached != null) {
      final config = _tryParse(cached, ConfigOrigin.cached);
      if (config != null && config.version >= bundled.version) return config;
      await _prefs.remove(PrefKeys.providerConfigCache);
    }
    return bundled;
  }

  static ProviderConfig? _tryParse(String raw, ConfigOrigin origin) {
    try {
      return ProviderConfig.parse(raw, origin);
    } catch (_) {
      return null;
    }
  }

  /// Returns null when the remote file is unreachable, invalid, or older than
  /// the bundled config (e.g. a new build whose rules are not on `main` yet).
  Future<ProviderConfig?> fetchRemote(String url) async {
    try {
      final res = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 5),
          headers: const {'Cache-Control': 'no-cache'},
        ),
      );
      final raw = res.data;
      if (raw == null) return null;
      final config = ProviderConfig.parse(raw, ConfigOrigin.remote);
      if (config.providers.isEmpty) return null;
      if (config.version < (await _loadBundled()).version) return null;
      await _prefs.setString(PrefKeys.providerConfigCache, raw);
      return config;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearCache() => _prefs.remove(PrefKeys.providerConfigCache);
}
