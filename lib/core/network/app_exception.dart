import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

/// An error with a short, uppercase, monospace-friendly message for the UI.
class AppException implements Exception {
  const AppException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => 'AppException($message${cause == null ? '' : ', $cause'})';
}

/// No provider produced a playable stream for the requested episode.
class NoStreamsException extends AppException {
  const NoStreamsException(super.message, {this.failures = const {}});

  /// Provider id -> reason.
  final Map<String, String> failures;
}

/// Turn any error into a terse label like `TIMED OUT` or `HTTP 429`.
String describeError(Object error) {
  if (error is AppException) return error.message;
  if (error is DioException) {
    final type = error.type;
    if (type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.sendTimeout ||
        type == DioExceptionType.receiveTimeout) {
      return 'TIMED OUT';
    }
    if (type == DioExceptionType.badResponse) {
      final code = error.response?.statusCode;
      if (code == 429) return 'HTTP 429 · RATE LIMITED, TRY AGAIN SHORTLY';
      return 'HTTP ${code ?? '???'}';
    }
    if (type == DioExceptionType.cancel) return 'CANCELLED';
    if (type == DioExceptionType.connectionError) return 'NETWORK UNREACHABLE';
    if (type == DioExceptionType.badCertificate) return 'BAD CERTIFICATE';
    if (error.error is SocketException) return 'NETWORK UNREACHABLE';
    return 'NETWORK ERROR';
  }
  if (error is SocketException) return 'NETWORK UNREACHABLE';
  if (error is TimeoutException) return 'TIMED OUT';
  if (error is FormatException) return 'MALFORMED RESPONSE';
  return 'UNEXPECTED ERROR';
}
