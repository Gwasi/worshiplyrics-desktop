import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'app_log.dart';

/// Loopback HTTP proxy used when media_kit (mpv/FFmpeg) plays YouTube streams.
///
/// It solves two problems for `googlevideo.com` stream URLs:
///  1. YouTube's adaptive stream URLs (`c=ANDROID`/`iOS`, `rqh=1`) reject
///     FFmpeg's default `Range: bytes=0-` and unbounded ranges with HTTP 403.
///     YouTube accepts bounded ranges of up to ~10 MiB; the proxy rewrites
///     every range into bounded 8 MiB upstream requests.
///  2. mpv's FFmpeg TLS backend on Windows has no system CA store, so it
///     cannot verify HTTPS streams unless given `--tls-ca-file`. Dart's HTTP
///     client already trusts the bundled Mozilla roots, so upstream TLS happens
///     in Dart and mpv only sees plain HTTP on loopback.
class MpvStreamProxy {
  MpvStreamProxy._();

  static final MpvStreamProxy instance = MpvStreamProxy._();

  /// One upstream range request. YouTube accepts up to ~10 MiB (50 MiB is
  /// rejected with 403); 8 MiB stays safely under the limit and bounds how
  /// much is fetched when a player closes its connection mid-chunk.
  static const int _chunkSize = 8 * 1024 * 1024;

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
  final Map<String, Uri> _byToken = {};
  final Map<String, String> _tokenByUrl = {};

  /// Returns a loopback proxy URL for [upstream] when it is a googlevideo
  /// stream with a known `clen`; otherwise returns [upstream] unchanged.
  Future<Uri> localUrl(Uri upstream) async {
    final clen = int.tryParse(upstream.queryParameters['clen'] ?? '');
    if (clen == null ||
        clen <= 0 ||
        !upstream.host.endsWith('googlevideo.com')) {
      return upstream;
    }
    final server = await _ensureServer();
    if (server == null) return upstream;
    final key = upstream.toString();
    var token = _tokenByUrl[key];
    if (token == null) {
      token = '${_nextToken++}';
      _tokenByUrl[key] = token;
      _byToken[token] = upstream;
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

  Future<void> _handle(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    final upstream =
        segments.length == 2 && segments[0] == 's'
            ? _byToken[segments[1]]
            : null;
    final response = request.response;
    if (upstream == null) {
      response.statusCode = HttpStatus.notFound;
      response.contentLength = 0;
      await response.close();
      return;
    }
    final total = int.tryParse(upstream.queryParameters['clen'] ?? '') ?? 0;
    if (total <= 0) {
      response.statusCode = HttpStatus.badGateway;
      response.contentLength = 0;
      await response.close();
      return;
    }
    if (request.method == 'HEAD') {
      response.statusCode = HttpStatus.ok;
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(HttpHeaders.connectionHeader, 'close');
      response.contentLength = total;
      await response.close();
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
    var start = 0;
    var end = total - 1;
    if (match != null) {
      start = int.parse(match.group(1)!);
      final rawEnd = match.group(2)!;
      end = rawEnd.isEmpty ? total - 1 : int.parse(rawEnd);
    }
    if (end >= total) end = total - 1;
    if (start < 0 || start > end || start >= total) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
      response.contentLength = 0;
      await response.close();
      return;
    }

    var detached = false;
    try {
      final firstPos = start;
      final firstEnd = math.min(end, firstPos + _chunkSize - 1);
      final firstUp = await _openChunk(upstream, firstPos, firstEnd);
      if (firstUp.statusCode != HttpStatus.partialContent) {
        appLog(
          'mpv-proxy: upstream status ${firstUp.statusCode} '
          'for ${upstream.host}',
        );
        await firstUp.drain();
        response.statusCode = HttpStatus.badGateway;
        response.contentLength = 0;
        await response.close();
        return;
      }
      final contentType =
          firstUp.headers.value(HttpHeaders.contentTypeHeader) ??
          upstream.queryParameters['mime'] ??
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

      var pos = firstPos;
      HttpClientResponse? upRes = firstUp;
      try {
        while (pos <= end && !closed) {
          final chunkEnd = math.min(end, pos + _chunkSize - 1);
          if (upRes == null) {
            upRes = await _openChunk(upstream, pos, chunkEnd);
            if (upRes.statusCode != HttpStatus.partialContent) {
              appLog(
                'mpv-proxy: upstream status ${upRes.statusCode} '
                'at byte $pos',
              );
              await upRes.drain();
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

  Future<HttpClientResponse> _openChunk(
    Uri upstream,
    int start,
    int end,
  ) async {
    final request = await _client!.getUrl(upstream);
    for (final entry in _upstreamHeaders.entries) {
      request.headers.set(entry.key, entry.value);
    }
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
    return request.close().timeout(const Duration(seconds: 15));
  }
}
