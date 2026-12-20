import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/api_endpoints.dart';
import '../../core/network/dio_client.dart';
import '../models/skip_interval.dart';

/// Fetches community OP/ED timestamps from AniSkip (keyed by MAL id).
class AniSkipService {
  AniSkipService(this._dio);

  final Dio _dio;
  final Map<String, List<SkipInterval>> _cache = {};

  Future<List<SkipInterval>> fetch(int malId, int episode) async {
    final key = '$malId:$episode';
    final hit = _cache[key];
    if (hit != null) return hit;
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.aniskipSkipTimes(malId, episode),
        options: Options(
          responseType: ResponseType.json,
          receiveTimeout: const Duration(seconds: 6),
          // AniSkip answers 404 with {"found": false} when nothing is known.
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final body = res.data;
      if (body == null || body['found'] != true) {
        _cache[key] = const [];
        return const [];
      }
      final out = <SkipInterval>[];
      for (final r in (body['results'] as List? ?? const [])) {
        if (r is! Map) continue;
        final type = SkipType.parse(r['skipType'] as String?);
        final interval = r['interval'];
        if (type == null || interval is! Map) continue;
        final start = (interval['startTime'] as num?)?.toDouble();
        final end = (interval['endTime'] as num?)?.toDouble();
        if (start == null || end == null || end <= start) continue;
        out.add(
          SkipInterval(
            type: type,
            start: Duration(milliseconds: (start * 1000).round()),
            end: Duration(milliseconds: (end * 1000).round()),
          ),
        );
      }
      out.sort((a, b) => a.start.compareTo(b.start));
      _cache[key] = out;
      return out;
    } catch (_) {
      // Skip markers are a nicety; never let them break playback.
      return const [];
    }
  }
}

final aniSkipServiceProvider = Provider<AniSkipService>(
  (ref) => AniSkipService(ref.watch(dioProvider)),
);
