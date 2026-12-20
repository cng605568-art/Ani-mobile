import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/stream_source.dart';
import '../constants/http_defaults.dart';
import '../network/app_exception.dart';
import '../network/dio_client.dart';
import '../network/hls_playlist.dart';

class DownloadResult {
  const DownloadResult({required this.path, required this.bytes});

  /// Playable entry point (`master.m3u8`, `video.m3u8` or `video.mp4`).
  final String path;
  final int bytes;
}

class _Resource {
  const _Resource(this.uri, this.fileName);

  final Uri uri;
  final String fileName;
}

class _PlaylistPlan {
  const _PlaylistPlan(this.rewritten, this.resources);

  final String rewritten;
  final List<_Resource> resources;
}

/// Saves a stream to local storage for offline playback.
///
/// Progressive files are downloaded as-is. HLS is mirrored: the chosen
/// variant (and its separate audio rendition, if any), every segment, init
/// section and AES key are downloaded and the playlists are rewritten to
/// point at the local files, which libmpv then plays directly.
class MediaDownloader {
  MediaDownloader(this._dio);

  final Dio _dio;

  static const int _concurrency = 4;
  static const Set<String> _segmentExtensions = {
    '.ts', '.m4s', '.mp4', '.m4v', '.m4a', '.aac', '.mp3', '.vtt', '.webvtt', '.cmfv', '.cmfa',
  };

  Future<DownloadResult> download({
    required StreamSource source,
    required Directory dir,
    required int preferredHeight,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    if (!dir.existsSync()) await dir.create(recursive: true);
    final kind = source.kind == StreamKind.unknown ? StreamKind.guess(source.url) : source.kind;
    if (kind == StreamKind.mp4) {
      return _downloadFile(source, dir, onProgress, cancelToken);
    }
    return _downloadHls(source, dir, preferredHeight, onProgress, cancelToken);
  }

  Future<DownloadResult> _downloadFile(
    StreamSource source,
    Directory dir,
    void Function(double) onProgress,
    CancelToken? cancelToken,
  ) async {
    final ext = _extension(Uri.parse(source.url), '.mp4');
    final file = File('${dir.path}/video$ext');
    await _dio.download(
      source.url,
      file.path,
      cancelToken: cancelToken,
      options: Options(headers: HttpDefaults.merge(source.headers), receiveTimeout: const Duration(seconds: 30)),
      onReceiveProgress: (received, total) {
        if (total > 0) onProgress(received / total);
      },
    );
    return DownloadResult(path: file.path, bytes: await file.length());
  }

  Future<DownloadResult> _downloadHls(
    StreamSource source,
    Directory dir,
    int preferredHeight,
    void Function(double) onProgress,
    CancelToken? cancelToken,
  ) async {
    final headers = HttpDefaults.merge(source.headers);
    var (body, base) = await _getPlaylist(source.url, headers, cancelToken);

    HlsVariant? variant;
    HlsRendition? audio;
    if (HlsPlaylist.isMaster(body)) {
      final master = HlsPlaylist.parseMaster(body, base);
      if (master.variants.isEmpty) throw const AppException('EMPTY MASTER PLAYLIST');
      variant = _chooseVariant(master.variants, source.bandwidthCap, preferredHeight);
      audio = master.audioFor(variant.audioGroup);
      (body, base) = await _getPlaylist(variant.uri.toString(), headers, cancelToken);
    }

    final videoPlan = _plan(body, base, 'v');
    _PlaylistPlan? audioPlan;
    final audioUri = audio?.uri;
    if (audioUri != null) {
      final (audioBody, audioBase) = await _getPlaylist(audioUri.toString(), headers, cancelToken);
      audioPlan = _plan(audioBody, audioBase, 'a');
    }

    final resources = [...videoPlan.resources, ...?audioPlan?.resources];
    if (resources.isEmpty) throw const AppException('PLAYLIST HAS NO SEGMENTS');
    final bytes = await _downloadAll(resources, dir, headers, onProgress, cancelToken);

    await File('${dir.path}/video.m3u8').writeAsString(videoPlan.rewritten);
    if (audioPlan == null || variant == null) {
      return DownloadResult(path: '${dir.path}/video.m3u8', bytes: bytes);
    }

    await File('${dir.path}/audio.m3u8').writeAsString(audioPlan.rewritten);
    final resolution = (variant.width != null && variant.height != null)
        ? ',RESOLUTION=${variant.width}x${variant.height}'
        : '';
    final codecs = variant.codecs != null ? ',CODECS="${variant.codecs}"' : '';
    final master = StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="${audio!.name ?? 'Audio'}",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"')
      ..writeln('#EXT-X-STREAM-INF:BANDWIDTH=${variant.bandwidth}$resolution$codecs,AUDIO="aud"')
      ..writeln('video.m3u8');
    await File('${dir.path}/master.m3u8').writeAsString(master.toString());
    return DownloadResult(path: '${dir.path}/master.m3u8', bytes: bytes);
  }

  HlsVariant _chooseVariant(List<HlsVariant> variants, int? cap, int preferredHeight) {
    if (cap != null) {
      final exact = variants.where((v) => v.bandwidth == cap);
      if (exact.isNotEmpty) return exact.first;
      final under = variants.where((v) => v.bandwidth <= cap).toList()
        ..sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
      if (under.isNotEmpty) return under.first;
    }
    return HlsPlaylist.pickVariant(variants, preferredHeight);
  }

  Future<(String, Uri)> _getPlaylist(String url, Map<String, String> headers, CancelToken? cancelToken) async {
    final res = await _dio.get<String>(
      url,
      cancelToken: cancelToken,
      options: Options(headers: headers, responseType: ResponseType.plain),
    );
    final body = res.data ?? '';
    if (!HlsPlaylist.looksLikeHls(body)) throw const AppException('NOT AN HLS PLAYLIST');
    return (body, res.realUri);
  }

  _PlaylistPlan _plan(String body, Uri base, String prefix) {
    final local = <String, String>{};
    final resources = <_Resource>[];
    var segments = 0;
    var keys = 0;
    var inits = 0;

    String localFor(Uri abs, String kind) {
      final k = abs.toString();
      final existing = local[k];
      if (existing != null) return existing;
      final String name;
      if (kind == 'key') {
        name = '${prefix}k${++keys}.key';
      } else if (kind == 'init') {
        name = '${prefix}init${++inits}${_extension(abs, '.mp4')}';
      } else {
        name = '${prefix}s${(++segments).toString().padLeft(5, '0')}${_extension(abs, '.ts')}';
      }
      local[k] = name;
      resources.add(_Resource(abs, name));
      return name;
    }

    final out = StringBuffer();
    var hasEndList = false;
    for (final raw in body.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (!line.startsWith('#')) {
        out.writeln(localFor(base.resolve(line), 'seg'));
        continue;
      }
      if (line.startsWith('#EXT-X-ENDLIST')) hasEndList = true;
      if (line.startsWith('#EXT-X-PART') ||
          line.startsWith('#EXT-X-PRELOAD-HINT') ||
          line.startsWith('#EXT-X-RENDITION-REPORT') ||
          line.startsWith('#EXT-X-SERVER-CONTROL') ||
          line.startsWith('#EXT-X-SKIP')) {
        continue; // Low-latency HLS tags make no sense offline.
      }
      if (line.startsWith('#EXT-X-KEY') || line.startsWith('#EXT-X-MAP')) {
        final isMap = line.startsWith('#EXT-X-MAP');
        out.writeln(
          line.replaceFirstMapped(RegExp(r'URI="([^"]+)"'), (m) {
            final uri = m.group(1)!;
            if (uri.startsWith('skd://') || uri.startsWith('data:')) return m.group(0)!;
            return 'URI="${localFor(base.resolve(uri), isMap ? 'init' : 'key')}"';
          }),
        );
        continue;
      }
      out.writeln(line);
    }
    if (!hasEndList) out.writeln('#EXT-X-ENDLIST');
    return _PlaylistPlan(out.toString(), resources);
  }

  Future<int> _downloadAll(
    List<_Resource> resources,
    Directory dir,
    Map<String, String> headers,
    void Function(double) onProgress,
    CancelToken? cancelToken,
  ) async {
    var next = 0;
    var completed = 0;
    var bytes = 0;

    Future<void> worker() async {
      while (next < resources.length) {
        final r = resources[next++];
        final target = File('${dir.path}/${r.fileName}');
        await _fetchWithRetry(r.uri.toString(), target.path, headers, cancelToken);
        bytes += await target.length();
        completed++;
        onProgress(completed / resources.length);
      }
    }

    await Future.wait(List.generate(_concurrency, (_) => worker()));
    return bytes;
  }

  Future<void> _fetchWithRetry(
    String url,
    String path,
    Map<String, String> headers,
    CancelToken? cancelToken,
  ) async {
    for (var attempt = 1;; attempt++) {
      try {
        await _dio.download(
          url,
          path,
          cancelToken: cancelToken,
          options: Options(headers: headers, receiveTimeout: const Duration(seconds: 30)),
        );
        return;
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel || attempt >= 3) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
    }
  }

  static String _extension(Uri uri, String fallback) {
    final last = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last.toLowerCase();
    final dot = last.lastIndexOf('.');
    if (dot < 0) return fallback;
    final ext = last.substring(dot);
    if (fallback == '.ts') return _segmentExtensions.contains(ext) ? ext : fallback;
    return RegExp(r'^\.[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
  }
}

final mediaDownloaderProvider = Provider<MediaDownloader>(
  (ref) => MediaDownloader(ref.watch(dioProvider)),
);
