import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'app_log.dart';

/// One upstream stream registered with the loopback proxy.
class _ProxyTarget {
  _ProxyTarget({required this.upstream, this.headers, this.total});

  final Uri upstream;

  /// Headers to send upstream (yt-dlp's `http_headers`); null keeps the
  /// default browser User-Agent used for youtube_explode URLs.
  final Map<String, String>? headers;

  /// Total stream size in bytes; may be learned from the first ranged
  /// response when the URL has no `clen` parameter.
  int? total;

  /// googlevideo rejects large ranges for some clients: VISIONOS serves at
  /// most a few hundred KiB per request, while TVHTML5/Android accept 8 MiB.
  int get chunkSize =>
      upstream.queryParameters['c'] == 'VISIONOS'
          ? MpvStreamProxy._visionosChunkSize
          : MpvStreamProxy._chunkSize;
}

/// Loopback HTTP proxy used when media_kit (mpv/FFmpeg) plays YouTube streams.
///
/// It solves three problems for `googlevideo.com` stream URLs:
///  1. YouTube's adaptive stream URLs reject FFmpeg's default
///     `Range: bytes=0-` and unbounded ranges with HTTP 403. The proxy
///     rewrites every range into bounded upstream requests.
///  2. mpv's FFmpeg TLS backend on Windows/macOS has no system CA store, so it
///     cannot verify HTTPS streams unless given `--tls-ca-file`. Dart's HTTP
///     client already trusts the bundled Mozilla roots, so upstream TLS happens
///     in Dart and mpv only sees plain HTTP on loopback.
///  3. URLs returned by yt-dlp only answer 200/206 when sent yt-dlp's
///     `http_headers` (User-Agent/Accept/…); the proxy forwards them.
class MpvStreamProxy {
  MpvStreamProxy._();

  static final MpvStreamProxy instance = MpvStreamProxy._();

  /// One upstream range request. YouTube accepts up to ~10 MiB (50 MiB is
  /// rejected with 403); 8 MiB stays safely under the limit and bounds how
  /// much is fetched when a player closes its connection mid-chunk.
  static const int _chunkSize = 8 * 1024 * 1024;

  /// VISIONOS stream URLs reject ranges of 1 MiB and larger; 256 KiB is the
  /// largest tested size that still works with them.
  static const int _visionosChunkSize = 256 * 1024;

  static const Map<String, String> _upstreamHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/96.0.4664.18 Safari/537.36',
    'Accept-Encoding': 'identity',
  };

  HttpServer? _server;
  HttpClient? _client;
  Future<HttpServer?>? _starting;
  int _nextToken = 0;
  final Map<String, _ProxyTarget> _byToken = {};
  final Map<String, String> _tokenByUrl = {};

  /// Returns a loopback proxy URL for [upstream] when it is a googlevideo
  /// stream; otherwise returns [upstream] unchanged.
  ///
  /// [headers] are forwarded upstream (yt-dlp formats carry a User-Agent and
  /// Accept/Accept-Language that googlevideo requires; some URLs answer 403
  /// with any other User-Agent). [totalBytes] is a fallback size when the
  /// URL has no `clen` parameter; when both are missing the proxy learns the
  /// size from the first ranged response's `Content-Range`.
  Future<Uri> localUrl(
    Uri upstream, {
    Map<String, String>? headers,
    int? totalBytes,
  }) async {
    if (!upstream.host.endsWith('googlevideo.com')) {
      return upstream;
    }
    final server = await _ensureServer();
    if (server == null) return upstream;
    final clen = int.tryParse(upstream.queryParameters['clen'] ?? '');
    final total = (clen != null && clen > 0)
        ? clen
        : ((totalBytes != null && totalBytes > 0) ? totalBytes : null);
    final headerKey = headers == null || headers.isEmpty
        ? ''
        : headers.entries
            .map((e) => '${e.key.toLowerCase()}=${e.value}')
            .join('&');
    final key = '${upstream.toString()}|$headerKey';
    var token = _tokenByUrl[key];
    if (token == null) {
      token = '${_nextToken++}';
      _tokenByUrl[key] = token;
      _byToken[token] = _ProxyTarget(
        upstream: upstream,
        headers: headers == null || headers.isEmpty
            ? null
            : Map<String, String>.unmodifiable(headers),
        total: total,
      );
    } else if (total != null && _byToken[token]!.total == null) {
      _byToken[token]!.total = total;
    }
    return Uri.parse('http://127.0.0.1:${server.port}/s/$token');
  }

  Future<HttpServer?> _ensureServer() {
    if (_server != null) return Future.value(_server);
    return _starting ??= _startServer();
  }

  Future<HttpServer?> _startServer() async {
    try {
      final client =
          HttpClient()
            ..autoUncompress = false
            ..connectionTimeout = const Duration(seconds: 15);
      _client = client;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(
        (request) {
          unawaited(
            _handle(request).catchError((Object e) {
              appLog('mpv-proxy: handler failed: $e');
            }),
          );
        },
        onError: (Object e) {
          appLog('mpv-proxy: server error: $e');
        },
      );
      _server = server;
      appLog('mpv-proxy: listening on 127.0.0.1:${server.port}');
      return server;
    } catch (e) {
      appLog('mpv-proxy: failed to start: $e');
      return null;
    }
  }

  static final RegExp _rangeRe = RegExp(r'^bytes=(\d+)-(\d*)$');
  static final RegExp _contentRangeRe = RegExp(r'bytes\s+\d+-\d+/(\d+)');

  static int? _totalFromResponse(HttpClientResponse response) {
    final contentRange = response.headers.value(HttpHeaders.contentRangeHeader);
    if (contentRange == null) return null;
    final match = _contentRangeRe.firstMatch(contentRange);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<void> _handle(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    final target =
        segments.length == 2 && segments[0] == 's'
            ? _byToken[segments[1]]
            : null;
    final response = request.response;
    if (target == null) {
      response.statusCode = HttpStatus.notFound;
      response.contentLength = 0;
      await response.close();
      return;
    }
    if (request.method == 'HEAD') {
      await _handleHead(target, response);
      return;
    }
    if (request.method != 'GET') {
      response.statusCode = HttpStatus.methodNotAllowed;
      response.contentLength = 0;
      await response.close();
      return;
    }

    final range = request.headers.value(HttpHeaders.rangeHeader)?.trim();
    final match = range == null ? null : _rangeRe.firstMatch(range);
    final start = match == null ? 0 : int.parse(match.group(1)!);
    final rawEnd = match?.group(2) ?? '';
    final requestedEnd = rawEnd.isEmpty ? null : int.parse(rawEnd);
    final chunkSize = target.chunkSize;
    final firstChunkEnd = requestedEnd == null
        ? start + chunkSize - 1
        : math.min(requestedEnd, start + chunkSize - 1);

    var detached = false;
    try {
      final firstUp = await _openChunk(target, start, firstChunkEnd);
      if (firstUp.statusCode != HttpStatus.partialContent) {
        if (firstUp.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
          final contentRange =
              firstUp.headers.value(HttpHeaders.contentRangeHeader);
          await firstUp.drain<void>();
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          if (contentRange != null) {
            response.headers.set(
              HttpHeaders.contentRangeHeader,
              contentRange,
            );
          }
          response.contentLength = 0;
          await response.close();
          return;
        }
        appLog(
          'mpv-proxy: upstream status ${firstUp.statusCode} '
          'for ${target.upstream.host} (range $start-$firstChunkEnd)',
        );
        await firstUp.drain<void>();
        response.statusCode = HttpStatus.badGateway;
        response.contentLength = 0;
        await response.close();
        return;
      }

      // `clen` is missing on some formats (e.g. some muxed 360p URLs);
      // every 206 Content-Range carries the total size instead.
      final total = _totalFromResponse(firstUp) ?? target.total;
      if (total == null || total <= 0) {
        appLog('mpv-proxy: upstream did not report a total size');
        await firstUp.drain<void>();
        response.statusCode = HttpStatus.badGateway;
        response.contentLength = 0;
        await response.close();
        return;
      }
      target.total = total;
      final end =
          requestedEnd == null ? total - 1 : math.min(requestedEnd, total - 1);
      if (start > end || start >= total) {
        await firstUp.drain<void>();
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers
            .set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        response.contentLength = 0;
        await response.close();
        return;
      }

      final contentType =
          firstUp.headers.value(HttpHeaders.contentTypeHeader) ??
          target.upstream.queryParameters['mime'] ??
          'application/octet-stream';
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(HttpHeaders.contentTypeHeader, contentType);
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(HttpHeaders.connectionHeader, 'close');
      response.contentLength = end - start + 1;
      final socket = await response.detachSocket(writeHeaders: true);
      detached = true;

      // Raw socket (not HttpResponse): writes fail promptly when the client
      // disconnects, so the handler stops fetching chunks instead of
      // downloading a whole video for a closed connection.
      socket.done.then<void>((_) {}, onError: (Object _) {});
      var closed = false;
      final readSub = socket.listen(
        (_) {},
        onDone: () {
          closed = true;
        },
        onError: (Object _) {
          closed = true;
        },
      );

      var pos = start;
      HttpClientResponse? upRes = firstUp;
      try {
        while (pos <= end && !closed) {
          final chunkEnd = math.min(end, pos + chunkSize - 1);
          if (upRes == null) {
            upRes = await _openChunk(target, pos, chunkEnd);
            if (upRes.statusCode != HttpStatus.partialContent) {
              appLog(
                'mpv-proxy: upstream status ${upRes.statusCode} '
                'at byte $pos',
              );
              await upRes.drain<void>();
              break;
            }
          }
          await for (final data in upRes.timeout(const Duration(seconds: 20))) {
            if (closed) break;
            socket.add(data);
          }
          upRes = null;
          if (closed) break;
          await socket.flush();
          pos = chunkEnd + 1;
        }
        if (closed) {
          socket.destroy();
        } else {
          await socket.close();
        }
        try {
          await readSub.cancel();
        } catch (_) {
          // Socket already gone.
        }
      } catch (e) {
        appLog('mpv-proxy: stream error: $e');
        socket.destroy();
        try {
          await readSub.cancel();
        } catch (_) {
          // Socket already gone.
        }
      }
    } catch (e) {
      appLog('mpv-proxy: request failed: $e');
      if (!detached) {
        try {
          response.statusCode = HttpStatus.badGateway;
          response.contentLength = 0;
          await response.close();
        } catch (_) {
          // Response already closed.
        }
      }
    }
  }

  /// HEAD must report the total length before any GET; ask upstream for a
  /// single byte when the size is not known yet.
  Future<void> _handleHead(_ProxyTarget target, HttpResponse response) async {
    var total = target.total;
    if (total == null || total <= 0) {
      try {
        final probe = await _openChunk(target, 0, 0);
        total = _totalFromResponse(probe);
        await probe.drain<void>();
        if (total != null && total > 0) target.total = total;
      } catch (e) {
        appLog('mpv-proxy: size probe failed: $e');
      }
    }
    if (total == null || total <= 0) {
      response.statusCode = HttpStatus.badGateway;
      response.contentLength = 0;
      await response.close();
      return;
    }
    response.statusCode = HttpStatus.ok;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(HttpHeaders.connectionHeader, 'close');
    response.contentLength = total;
    await response.close();
  }

  Future<HttpClientResponse> _openChunk(
    _ProxyTarget target,
    int start,
    int end,
  ) async {
    const maxTries = 10;
    for (var attempt = 0;; attempt++) {
      final request = await _client!.getUrl(target.upstream);
      final headers = <String, String>{
        ..._upstreamHeaders,
        ...?target.headers,
      };
      for (final entry in headers.entries) {
        if (entry.key.toLowerCase() == 'accept-encoding') continue;
        request.headers.set(entry.key, entry.value);
      }
      // We serve exact byte ranges to mpv; the upstream body must not be
      // transparently decompressed or ranged lengths would not match.
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
      final response =
          await request.close().timeout(const Duration(seconds: 15));
      // A freshly extracted googlevideo URL can answer 403 for the first
      // second or two before the edge starts accepting it. Retry briefly
      // instead of failing the player open (mpv's open timeout is 20 s).
      if (response.statusCode != HttpStatus.forbidden ||
          attempt + 1 >= maxTries) {
        return response;
      }
      if (attempt == 0) {
        appLog(
          'mpv-proxy: upstream 403 for ${target.upstream.host}, retrying',
        );
      }
      await response.drain<void>();
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
  }
}
