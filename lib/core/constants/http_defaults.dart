/// Default HTTP behaviour shared by the API client, the stream validator,
/// the downloader and the libmpv player.
abstract final class HttpDefaults {
  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const Map<String, String> headers = {
    'User-Agent': userAgent,
    'Accept': '*/*',
  };

  static const Duration connectTimeout = Duration(seconds: 6);
  static const Duration receiveTimeout = Duration(seconds: 15);

  /// Per-request budget for checking that a stream URL is alive.
  static const Duration validationTimeout = Duration(milliseconds: 2500);

  /// Budget for a single provider to return its candidate sources.
  static const Duration providerTimeout = Duration(seconds: 6);

  /// After the first playable source validates, wait this long for a
  /// higher-priority or better-quality source before committing.
  static const Duration resolveGraceWindow = Duration(milliseconds: 350);

  /// Merge provider-specific headers over the defaults.
  static Map<String, String> merge(Map<String, String>? extra) => {
        ...headers,
        if (extra != null) ...extra,
      };
}
