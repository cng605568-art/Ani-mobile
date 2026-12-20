import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/http_defaults.dart';
import 'app_exception.dart';
import 'dio_client.dart';

class ProbeResult {
  const ProbeResult({
    required this.ok,
    required this.latency,
    this.statusCode,
    this.body,
    this.contentType,
    this.finalUri,
    this.error,
  });

  final bool ok;
  final Duration latency;
  final int? statusCode;

  /// Response body for manifest probes.
  final String? body;
  final String? contentType;

  /// URL after redirects; relative playlist entries resolve against this.
  final Uri? finalUri;
  final String? error;
}

/// Checks whether the device is online and whether a given stream URL is
/// actually serving media, timing each probe so faster mirrors can win.
class ReachabilityTester {
  ReachabilityTester(this._dio);

  final Dio _dio;

  Future<bool> isOnline({Duration timeout = const Duration(seconds: 2)}) async {
    try {
      final result =
          await InternetAddress.lookup('graphql.anilist.co').timeout(timeout);
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// GET a playlist and confirm it is a real `#EXTM3U` document.
  Future<ProbeResult> probeManifest(
    String url, {
    Map<String, String>? headers,
    CancelToken? cancelToken,
  }) async {
    final watch = Stopwatch()..start();
    try {
      final res = await _dio.get<String>(
        url,
        cancelToken: cancelToken,
        options: Options(
          headers: HttpDefaults.merge(headers),
          responseType: ResponseType.plain,
        ),
      );
      watch.stop();
      final status = res.statusCode ?? 0;
      final body = res.data ?? '';
      final ok = status >= 200 && status < 300 && body.trimLeft().startsWith('#EXTM3U');
      return ProbeResult(
        ok: ok,
        latency: watch.elapsed,
        statusCode: status,
        body: body,
        contentType: res.headers.value(Headers.contentTypeHeader),
        finalUri: res.realUri,
        error: ok ? null : (status >= 400 ? 'HTTP $status' : 'NOT A PLAYLIST'),
      );
    } catch (e) {
      watch.stop();
      return ProbeResult(ok: false, latency: watch.elapsed, error: describeError(e));
    }
  }

  /// Confirm a progressive file (MP4/WebM) is reachable. Tries HEAD first and
  /// falls back to a 2-byte range GET for servers that reject HEAD.
  Future<ProbeResult> probeMedia(
    String url, {
    Map<String, String>? headers,
    CancelToken? cancelToken,
  }) async {
    final watch = Stopwatch()..start();
    try {
      var res = await _dio.head<void>(
        url,
        cancelToken: cancelToken,
        options: Options(headers: HttpDefaults.merge(headers)),
      );
      var status = res.statusCode ?? 0;
      if (status == 405 || status == 403 || status == 501) {
        final ranged = await _dio.get<ResponseBody>(
          url,
          cancelToken: cancelToken,
          options: Options(
            headers: {...HttpDefaults.merge(headers), 'Range': 'bytes=0-1'},
            responseType: ResponseType.stream,
          ),
        );
        try {
          await ranged.data?.stream.first.timeout(HttpDefaults.validationTimeout);
        } catch (_) {
          // Only the status line matters here.
        }
        res = Response<void>(
          requestOptions: ranged.requestOptions,
          statusCode: ranged.statusCode,
          headers: ranged.headers,
          redirects: ranged.redirects,
        );
        status = res.statusCode ?? 0;
      }
      watch.stop();
      final type = res.headers.value(Headers.contentTypeHeader)?.toLowerCase();
      final looksLikeHtml = type != null && type.contains('text/html');
      final ok = (status == 200 || status == 206) && !looksLikeHtml;
      return ProbeResult(
        ok: ok,
        latency: watch.elapsed,
        statusCode: status,
        contentType: type,
        finalUri: res.realUri,
        error: ok ? null : (looksLikeHtml ? 'HTML INSTEAD OF MEDIA' : 'HTTP $status'),
      );
    } catch (e) {
      watch.stop();
      return ProbeResult(ok: false, latency: watch.elapsed, error: describeError(e));
    }
  }
}

final reachabilityProvider = Provider<ReachabilityTester>(
  (ref) => ReachabilityTester(ref.watch(probeDioProvider)),
);
