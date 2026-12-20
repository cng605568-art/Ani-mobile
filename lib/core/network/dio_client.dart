import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/http_defaults.dart';

/// General-purpose client for JSON APIs and downloads.
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: HttpDefaults.connectTimeout,
      receiveTimeout: HttpDefaults.receiveTimeout,
      headers: HttpDefaults.headers,
      followRedirects: true,
      maxRedirects: 5,
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});

/// Short-fuse client used for reachability probes, so a dead mirror can never
/// hold up playback for longer than the validation budget.
final probeDioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: HttpDefaults.validationTimeout,
      receiveTimeout: HttpDefaults.validationTimeout,
      sendTimeout: HttpDefaults.validationTimeout,
      headers: HttpDefaults.headers,
      followRedirects: true,
      maxRedirects: 5,
      validateStatus: (status) => status != null && status < 600,
    ),
  );
  ref.onDispose(dio.close);
  return dio;
});
