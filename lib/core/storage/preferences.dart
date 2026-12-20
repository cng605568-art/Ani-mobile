import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loaded once in `main()` and injected with `overrideWithValue`, so every
/// repository can read synchronously during the first frame.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPreferencesProvider is overridden in main()'),
);

/// Storage keys, versioned so a schema change never crashes an old install.
abstract final class PrefKeys {
  static const settings = 'settings.v1';
  static const history = 'history.v1';
  static const offlineIndex = 'offline.v1';
  static const providerConfigCache = 'providers.config.cache.v1';
  static const recentSearches = 'search.recent.v1';
}
