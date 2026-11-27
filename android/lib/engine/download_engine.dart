/// Segmented HTTP download engine.
///
/// A port of the Windows build's `odm/engine.py`. The transfer runs on Dart's
/// event loop rather than threads: each segment is an async task doing
/// non-blocking socket reads, so parallelism costs no extra threads and the
/// UI isolate never blocks.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'models.dart';
import 'rate_limiter.dart';

const String userAgent = 'ODM/1.0 (+com.osmanit.odm)';
const int chunkSize = 256 * 1024;

/// Segments below this are not worth splitting further mid-flight.
const int minSplit = 2 * 1024 * 1024;

/// Without boost we stay conservative: a couple of streams is enough to cover
/// per-connection throttling without hammering the server.
const int plainConnections = 2;

/// The most one HTTP request asks for on a host that throttles long ranges.
///
/// YouTube's CDN serves a request for the whole remaining file at a fraction
/// of line speed, and a 10 MB range at full speed — measured at 3.6 MB/s
/// against 8.3 MB/s down a single connection. Asking for the file 10 MB at a
/// time, over a kept-alive connection, keeps every request in the fast band.
const int throttledRequestBytes = 10 * 1024 * 1024;

/// Hosts known to throttle long ranges, matched as a suffix of the host.
const List<String> _throttlingHosts = ['googlevideo.com'];

/// The most connections worth opening to a host in [_throttlingHosts].
///
/// YouTube's CDN gives each connection close to full speed once requests are
/// kept short, and starts stalling connections when one file has many open
/// at once: measured, 1–2 connections reached 8.4 MB/s and 8–16 only 6.5–6.9.
/// Four leaves headroom for a phone whose single connection is slow.
const int throttledHostConnections = 4;

bool _isThrottlingHost(String url) {
  try {
    final host = Uri.parse(url).host.toLowerCase();
    return _throttlingHosts.any(
      (suffix) => host == suffix || host.endsWith('.$suffix'),
    );
  } catch (_) {
    // A malformed URL fails later, where the error can be shown.
    return false;
  }
}

/// How large one request may be for [url]: null means "the whole segment".
int? requestCapFor(String url) =>
    _isThrottlingHost(url) ? throttledRequestBytes : null;

/// How many connections a [size]-byte file at [url] should get, given
/// [wanted] from the settings.
///
/// On a throttling host there is no point opening a connection for less than
/// one request's worth: a 9 MB audio track took 1 s down one connection and
/// 6.5 s split four ways, because the CDN parks one of the four.
int connectionsFor(String url, int wanted, int size) {
  if (!_isThrottlingHost(url)) return wanted;
  final byRequests = (size / throttledRequestBytes).ceil();
  return math.max(
    1,
    math.min(wanted, math.min(throttledHostConnections, byRequests)),
  );
}

/// How long a request runs before its speed is judged against its peers.
const Duration _slowCheckAfter = Duration(seconds: 6);

/// With boost on, a connection that delivers nothing for this long is
/// reopened rather than waited on for the full timeout. A CDN that parks one
/// connection out of several usually serves a fresh one straight away.
const Duration _stallAfter = Duration(seconds: 5);

/// A request running below this share of the per-connection average is
/// dropped and reopened. Servers that throttle per connection usually hand a
/// fresh one a fresh allowance, so this is how a stalled worker catches up.
const double _slowShare = 0.25;

/// HTTP statuses that retrying will not fix: the link is gone or expired.
const Set<int> _deadStatuses = {401, 403, 404, 410};

/// Attempts at a dead status before the download is failed rather than retried.
///
/// More than one, because a CDN occasionally refuses a single request from a
/// burst; enough to ride that out, few enough that an expired link says so in
/// seconds instead of spinning at 0% forever.
const int _deadStatusAttempts = 4;

/// Thrown inside a worker to drop a slow connection and reopen it at once.
class _SlowConnection implements Exception {
  const _SlowConnection();
}

/// An HTTP status, kept as a number so a dead link can be told from a blip.
class _StatusException extends HttpException {
  _StatusException(this.status) : super('HTTP $status');
  final int status;
}

/// Split [size] into roughly equal ranges, avoiding uselessly small parts.
List<Segment> planSegments(
  int size,
  int connections, {
  int minChunk = 1024 * 1024,
}) {
  final byChunk = size ~/ minChunk;
  final count = math.max(1, math.min(connections, byChunk == 0 ? 1 : byChunk));
  final base = size ~/ count;
  final extra = size % count;

  final segments = <Segment>[];
  var cursor = 0;
  for (var i = 0; i < count; i++) {
    final length = base + (i < extra ? 1 : 0);
    segments.add(Segment(i, cursor, cursor + length - 1));
    cursor += length;
  }
  return segments;
}

/// Read a filename from Content-Disposition, falling back to the URL path.
String filenameFrom(String url, HttpHeaders? headers) {
  final disposition = headers?.value('content-disposition') ?? '';

  // RFC 5987 form wins when present: it carries the real encoding.
  final extended = RegExp(
    r"""filename\*\s*=\s*([^']*)'([^']*)'([^;]+)""",
    caseSensitive: false,
  ).firstMatch(disposition);
  if (extended != null) {
    final decoded = _tryUnquote(extended.group(3)!.trim());
    final name = _sanitiseFilename(p.basename(decoded));
    if (name.isNotEmpty) return name;
  }

  final plain = RegExp(
    r'filename\s*=\s*"([^"]+)"|filename\s*=\s*([^;]+)',
    caseSensitive: false,
  ).firstMatch(disposition);
  if (plain != null) {
    final raw = (plain.group(1) ?? plain.group(2) ?? '').trim();
    final name = _sanitiseFilename(p.basename(_tryUnquote(raw)));
    if (name.isNotEmpty) return name;
  }

  try {
    final path = Uri.parse(url).path;
    final name = _sanitiseFilename(p.basename(Uri.decodeComponent(path)));
    if (name.isNotEmpty) return name;
  } catch (_) {
    // A malformed URL just means we fall through to the default name.
  }
  return 'download';
}

String _tryUnquote(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

/// Reduce a filename to a bare name, so it cannot escape its folder.
///
/// Windows-style separators are stripped too: a name can arrive from a server
/// running any OS, and `p.basename` on Android only knows about `/`.
String _safeName(String name) {
  final flattened = name.replaceAll(r'\', '/');
  final candidate = p.basename(flattened).trim();
  if (candidate.isEmpty || candidate == '.' || candidate == '..') {
    return 'download';
  }
  return candidate;
}

/// Strip characters that are illegal in Android filenames.
///
/// Returns empty when nothing meaningful survives, so the caller falls through
/// to its next source rather than saving a file called "_".
String _sanitiseFilename(String name) {
  var cleaned = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim();
  // A leading dot would hide the file from the gallery and most file managers.
  while (cleaned.startsWith('.')) {
    cleaned = cleaned.substring(1);
  }
  // "/" sanitises to "_", which is non-empty but carries no information.
  if (RegExp(r'^_+$').hasMatch(cleaned)) return '';
  if (cleaned.length > 150) {
    final ext = p.extension(cleaned);
    cleaned = cleaned.substring(0, 150 - ext.length) + ext;
  }
  return cleaned;
}

/// Thrown when a URL turns out to be a web page rather than a file.
class NotAFileException implements Exception {
  NotAFileException(this.url);

  final String url;

  @override
  String toString() =>
      'That link is a web page, not a file. If it is a video page, use '
      'Check link so ODM can find the video on it.';
}

/// Refuse a response that is a web page rather than a downloadable file.
///
/// Without this, pointing ODM at a video page saves the HTML itself: a few
/// hundred KB of markup with a video's filename on it, which looks exactly
/// like a corrupt download. Only pages are rejected — an unknown or missing
/// content type is still allowed through, since plenty of file servers send
/// application/octet-stream or nothing at all.
void _rejectWebPage(HttpClientResponse response, String url) {
  final type = response.headers.contentType;
  if (type == null) return;
  final mime = '${type.primaryType}/${type.subType}'.toLowerCase();

  const pageTypes = {'text/html', 'application/xhtml+xml'};
  if (!pageTypes.contains(mime)) return;

  // A Content-Disposition attachment means the server intends it as a file
  // even though it is markup — an .html the user genuinely asked to save.
  final disposition =
      response.headers.value('content-disposition')?.toLowerCase() ?? '';
  if (disposition.contains('attachment')) return;

  throw NotAFileException(url);
}

/// Discover size, resumability and filename without fetching the body.
Future<SourceInfo> probe(
  String url, {
  Duration timeout = const Duration(seconds: 20),
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
    request.headers.set('user-agent', userAgent);
    request.headers.set('accept-encoding', 'identity');
    // One byte is enough to learn the total from Content-Range.
    request.headers.set('range', 'bytes=0-0');
    headers.forEach(request.headers.set);

    final response = await request.close().timeout(timeout);
    final finalUrl = _resolveFinalUrl(url, response);
    final contentRange = response.headers.value('content-range') ?? '';

    // Drain the single byte so the connection can be reused or closed cleanly.
    await response.drain<void>().timeout(timeout, onTimeout: () {});

    // Before the web-page check: an error page is HTML too, and calling a
    // dead link "a web page" sends the user looking for the wrong fix.
    if (response.statusCode >= 400) {
      throw HttpException(
        response.statusCode == 404
            ? 'file not found on the server (404) — the link may be broken or expired'
            : 'server returned ${response.statusCode}',
        uri: Uri.parse(url),
      );
    }

    _rejectWebPage(response, url);

    if (response.statusCode == 206 && contentRange.contains('/')) {
      final tail = contentRange.split('/').last.trim();
      final size = int.tryParse(tail);
      return SourceInfo(
        url: finalUrl,
        size: size,
        resumable: size != null && size > 0,
        filename: filenameFrom(finalUrl, response.headers),
      );
    }

    // 200 to a ranged request means ranges are ignored: single stream only.
    final length = response.headers.contentLength;
    return SourceInfo(
      url: finalUrl,
      size: length > 0 ? length : null,
      resumable: false,
      filename: filenameFrom(finalUrl, response.headers),
    );
  } finally {
    client.close(force: true);
  }
}

String _resolveFinalUrl(String original, HttpClientResponse response) {
  final redirects = response.redirects;
  if (redirects.isEmpty) return original;
  return redirects.last.location.toString();
}

/// A single download: segmented and resumable when the server allows it.
class Download {
  Download({
    required this.url,
    required this.destDir,
    this.connections = 8,
    String? filename,
    this.timeout = const Duration(seconds: 30),
    RateLimiter? limiter,
    this.boost = true,
    this.requestHeaders = const {},
  }) : _forcedName = filename,
       limiter = limiter ?? RateLimiter();

  final String url;
  final String destDir;
  final int connections;
  final Duration timeout;
  final RateLimiter limiter;
  final bool boost;

  /// Extra headers a video extractor needs (Referer, Cookie) to be accepted.
  final Map<String, String> requestHeaders;

  String? _forcedName;

  /// Turns the name a server suggests into one that is free in [destDir].
  ///
  /// Only consulted when no name was given up front. Without it, two links
  /// that serve the same filename — or the same link queued twice — would
  /// both write to one file, and the second would overwrite the first.
  String Function(String name)? nameFor;

  SourceInfo? info;
  List<Segment> segments = [];
  final Progress progress = Progress();

  bool _stop = false;
  bool _paused = false;
  String? _lastError;

  /// Set when the server has refused this download for good; every worker
  /// winds down and the download ends in error instead of retrying forever.
  String? _fatal;

  bool get _halt => _stop || _fatal != null;

  /// Requests currently streaming a body, for the slow-connection check.
  int _streaming = 0;

  /// Rolling window of (timestamp, bytes) used to compute the live speed.
  final List<(DateTime, int)> _samples = [];
  DateTime _windowStart = DateTime.now();

  /// Held open so pause() can tear a stalled socket down immediately rather
  /// than waiting out its timeout.
  final List<HttpClient> _clients = [];

  /// How many streams to open. This is what the boost toggle buys you.
  int get activeConnections =>
      boost ? connections : math.min(connections, plainConnections);

  String get filename =>
      _forcedName ?? info?.filename ?? p.basename(Uri.parse(url).path);

  /// Always inside [destDir].
  ///
  /// A name read from a server is already stripped by [filenameFrom], but one
  /// supplied explicitly is not. Without reducing it to a bare basename,
  /// "../../../evil" would be written outside the download folder.
  String get targetPath => p.join(destDir, _safeName(filename));

  String get partPath => '$targetPath.part';

  /// Keyed by URL, not by filename: resume has to find this before the remote
  /// filename is known.
  String get metaPath {
    final digest = sha256.convert(utf8.encode(url)).toString().substring(0, 16);
    return p.join(destDir, '.odm-$digest.json');
  }

  // state persistence -------------------------------------------------

  Future<void> _saveMeta() async {
    final source = info;
    if (source == null || segments.isEmpty) return;
    final payload = {
      'url': url,
      'final_url': source.url,
      'size': source.size,
      'filename': p.basename(targetPath),
      'segments': segments.map((s) => s.toJson()).toList(),
    };
    try {
      // Write-then-rename, so a kill mid-write cannot leave a truncated file
      // that would silently discard the whole download's progress.
      final tmp = File('$metaPath.tmp');
      await tmp.writeAsString(jsonEncode(payload), flush: true);
      await tmp.rename(metaPath);
    } on FileSystemException {
      // Losing one checkpoint only costs a little re-downloading on resume.
    }
  }

  Future<bool> _loadMeta() async {
    final meta = File(metaPath);
    if (!await meta.exists()) return false;

    Map<String, dynamic> payload;
    try {
      payload = jsonDecode(await meta.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return false;
    }

    if (payload['url'] != url) return false;

    // This file is keyed by URL, so two downloads of one link share it — the
    // same link fetched again after a reinstall, say. One whose name was fixed
    // when it was queued must not adopt another's progress: the segment map
    // would mark bytes as done that its own part file never received.
    final recordedName = payload['filename'] as String?;
    final ownName = _forcedName;
    if (ownName != null &&
        recordedName != null &&
        recordedName != _safeName(ownName)) {
      return false;
    }

    final rawSegments = payload['segments'];
    if (rawSegments is! List || rawSegments.isEmpty) return false;

    final size = payload['size'] as int?;
    final restored = SourceInfo(
      url: (payload['final_url'] as String?) ?? url,
      size: size,
      resumable: true,
      filename: (payload['filename'] as String?) ?? 'download',
    );

    // partPath derives from info/_forcedName, so commit those before checking
    // that the partial data is actually still on disk.
    final savedInfo = info;
    final savedName = _forcedName;
    info = restored;
    _forcedName = _forcedName ?? payload['filename'] as String?;

    final part = File(partPath);
    if (!await part.exists() || await part.length() != (size ?? -1)) {
      info = savedInfo;
      _forcedName = savedName;
      return false;
    }

    segments = rawSegments
        .map((raw) => Segment.fromJson(raw as List<dynamic>))
        .toList();
    progress.downloaded = segments.fold(0, (sum, s) => sum + s.done);
    progress.total = size;
    return true;
  }

  // speed -------------------------------------------------------------

  void _noteBytes(int count) {
    final now = DateTime.now();
    progress.downloaded += count;
    _samples.add((now, count));

    final cutoff = now.subtract(const Duration(seconds: 3));
    while (_samples.isNotEmpty && _samples.first.$1.isBefore(cutoff)) {
      // The evicted sample's timestamp is where the retained window now begins.
      _windowStart = _samples.removeAt(0).$1;
    }
    if (_windowStart.isBefore(cutoff)) _windowStart = cutoff;

    if (_samples.length > 1) {
      // Measure from just before the first retained sample, so its bytes are
      // counted over the window that actually produced them.
      final span = now.difference(_windowStart).inMicroseconds / 1e6;
      final moved = _samples.fold(0, (sum, s) => sum + s.$2);
      progress.speed = span > 0 ? moved / span : 0.0;
    }
  }

  // work stealing -----------------------------------------------------

  bool get _workOutstanding => segments.any((s) => !s.complete);

  /// Halve the largest lagging segment and take the tail of it.
  ///
  /// Without this, one slow connection holds up the whole transfer while the
  /// workers that already finished sit idle.
  Segment? _stealWork() {
    if (!boost) return null;

    Segment? candidate;
    var bestRemaining = minSplit;
    for (final segment in segments) {
      if (segment.complete) continue;
      if (segment.remaining > bestRemaining) {
        candidate = segment;
        bestRemaining = segment.remaining;
      }
    }
    if (candidate == null) return null;

    // Cut the untouched tail in half; the original worker keeps writing into
    // the front half and stops at the new boundary.
    final splitAt = candidate.end - bestRemaining ~/ 2;
    if (splitAt <= candidate.start + candidate.done) return null;

    final tail = Segment(segments.length, splitAt + 1, candidate.end);
    candidate.end = splitAt;
    segments.add(tail);
    return tail;
  }

  // workers -----------------------------------------------------------

  /// Fetch a segment, then keep stealing work until nothing is left.
  ///
  /// A worker that runs dry does not exit while other segments are still
  /// lagging: it splits the tail off the slowest one and helps finish it.
  /// That is what makes boost measurably faster rather than a label.
  Future<void> _worker(Segment initial, RandomAccessFile handle) async {
    Segment? segment = initial;
    while (segment != null && !_halt) {
      await _fetchSegment(segment, handle);
      if (_halt || !segment.complete) return;

      segment = _stealWork();
      while (segment == null && boost && _workOutstanding && !_halt) {
        // Nothing splittable yet, but peers are still going. Wait for a laggard
        // to fall far enough behind to be worth halving.
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (_halt) return;
        segment = _stealWork();
      }
    }
  }

  /// Fetch [segment] into its region of the part file.
  ///
  /// One connection is opened and kept for the whole segment. On a host that
  /// throttles long ranges the segment is asked for in [requestCapFor]-sized
  /// pieces down that one connection, so each piece costs a request but no
  /// new handshake.
  Future<void> _fetchSegment(Segment segment, RandomAccessFile handle) async {
    var attempt = 0;
    var deadStatusSeen = 0;
    final cap = requestCapFor(info!.url);
    HttpClient? client;

    void dropClient() {
      final c = client;
      if (c == null) return;
      _clients.remove(c);
      c.close(force: true);
      client = null;
    }

    try {
      while (!segment.complete && !_halt) {
        await _awaitResume();
        if (_halt) return;

        final start = segment.start + segment.done;
        final requestEnd = cap == null
            ? segment.end
            : math.min(segment.end, start + cap - 1);

        final http = client ??= HttpClient()
          ..connectionTimeout = timeout
          ..idleTimeout = const Duration(seconds: 15);
        if (!_clients.contains(http)) _clients.add(http);

        try {
          final request = await http
              .getUrl(Uri.parse(info!.url))
              .timeout(timeout);
          request.headers.set('user-agent', userAgent);
          request.headers.set('accept-encoding', 'identity');
          request.headers.set('range', 'bytes=$start-$requestEnd');
          requestHeaders.forEach(request.headers.set);

          final response = await request.close().timeout(timeout);
          if (response.statusCode != 206 && response.statusCode != 200) {
            await response.drain<void>().catchError((_) {});
            throw _StatusException(response.statusCode);
          }
          // A 200 carries the file from byte 0, which only lines up with this
          // segment when the segment starts there.
          if (response.statusCode == 200 && start != 0) {
            await response.drain<void>().catchError((_) {});
            throw const HttpException('server ignored the byte range');
          }

          var writeAt = start;
          final clock = Stopwatch()..start();
          var requestBytes = 0;
          _streaming++;
          try {
            await for (final block in response.timeout(
              boost ? _stallAfter : timeout,
            )) {
              if (_halt) return;
              await _awaitResume();
              if (_halt) return;

              await limiter.take(block.length);

              // A stealer may have moved segment.end since this response
              // opened, so never write past it.
              final wanted = segment.remaining;
              if (wanted <= 0) return;
              final data = block.length > wanted
                  ? block.sublist(0, wanted)
                  : block;

              await handle.setPosition(writeAt);
              await handle.writeFrom(data);
              writeAt += data.length;
              segment.done += data.length;
              requestBytes += data.length;
              _noteBytes(data.length);

              if (segment.complete) return;
              if (_isSlow(clock.elapsed, requestBytes, segment)) {
                throw const _SlowConnection();
              }
            }
          } on TimeoutException {
            // A stalled body under boost: reopen at once, like a slow one.
            if (boost) throw const _SlowConnection();
            rethrow;
          } finally {
            _streaming--;
          }

          // A full piece arrived; the next one goes down the same connection.
          if (writeAt > math.min(requestEnd, segment.end)) {
            attempt = 0;
            deadStatusSeen = 0;
            continue;
          }

          // The stream ended without filling the range: treat as a dropped
          // connection and retry from where it stopped.
          if (!segment.complete && !_halt) {
            throw const HttpException('connection closed early');
          }
        } on _SlowConnection {
          // Not an error: reconnect straight away, without backing off.
          dropClient();
        } catch (error) {
          dropClient();
          if (_halt) return;
          _lastError = _describeError(error);

          if (error is _StatusException &&
              _deadStatuses.contains(error.status)) {
            deadStatusSeen++;
            if (deadStatusSeen >= _deadStatusAttempts) {
              _fail(_deadLinkMessage(error.status));
              return;
            }
          }

          attempt++;
          // Back off a little on repeated failures, but keep retrying: a phone
          // switching cell towers should recover on its own.
          final backoff = math.min(attempt, 5);
          await Future<void>.delayed(Duration(seconds: backoff));
        }
      }
    } finally {
      dropClient();
    }
  }

  /// Whether the request that has moved [bytes] in [elapsed] is lagging far
  /// enough behind its peers to be worth reopening.
  ///
  /// Only judged with boost on, with peers to compare against, and with no
  /// speed cap — under a cap every connection is slow on purpose.
  bool _isSlow(Duration elapsed, int bytes, Segment segment) {
    if (!boost || limiter.rate > 0) return false;
    if (elapsed < _slowCheckAfter || _streaming < 2) return false;
    // Reconnecting costs a round trip; for the last stretch it is not worth it.
    if (segment.remaining < minSplit) return false;
    final share = progress.speed / _streaming;
    if (share <= 0) return false;
    final mine = bytes / (elapsed.inMicroseconds / 1e6);
    return mine < share * _slowShare;
  }

  /// End the download in error: every worker stops at its next check.
  void _fail(String message) {
    if (_fatal != null) return;
    _fatal = message;
    for (final client in List.of(_clients)) {
      client.close(force: true);
    }
  }

  String _deadLinkMessage(int status) => switch (status) {
    404 || 410 =>
      'The file is no longer on the server (HTTP $status). The link may have '
          'expired; add the download again from its page.',
    _ =>
      'The server refused the download (HTTP $status). Video links expire '
          'after a few hours; add it again from the video page.',
  };

  /// Fallback for servers that ignore Range: one stream, no resume.
  Future<void> _singleStream() async {
    final client = HttpClient()..connectionTimeout = timeout;
    _clients.add(client);
    final part = File(partPath);
    final sink = part.openWrite();

    try {
      final request = await client
          .getUrl(Uri.parse(info!.url))
          .timeout(timeout);
      request.headers.set('user-agent', userAgent);
      request.headers.set('accept-encoding', 'identity');
      requestHeaders.forEach(request.headers.set);

      final response = await request.close().timeout(timeout);
      if (response.statusCode >= 400) {
        throw HttpException('HTTP ${response.statusCode}');
      }

      await for (final block in response.timeout(timeout)) {
        if (_stop) return;
        await _awaitResume();
        if (_stop) return;
        await limiter.take(block.length);
        sink.add(block);
        _noteBytes(block.length);
      }
    } finally {
      await sink.close();
      _clients.remove(client);
      client.close(force: true);
    }
  }

  Future<void> _awaitResume() async {
    while (_paused && !_stop) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  String _describeError(Object error) {
    if (error is NotAFileException) return error.toString();
    if (error is SocketException) {
      return 'network unreachable — ${error.osError?.message ?? error.message}';
    }
    if (error is TimeoutException) return 'connection timed out';
    if (error is HttpException) return error.message;
    if (error is FileSystemException) {
      return 'storage error — ${error.osError?.message ?? error.message}';
    }
    return error.toString();
  }

  // public API --------------------------------------------------------

  Future<void> start() async {
    _stop = false;
    _paused = false;
    _lastError = null;
    _fatal = null;
    _streaming = 0;
    // A resumed download must not average against its old idle gap.
    _samples.clear();
    _windowStart = DateTime.now();
    progress.error = null;

    RandomAccessFile? handle;
    Timer? checkpoint;

    try {
      await Directory(destDir).create(recursive: true);

      final resumed = await _loadMeta();
      if (!resumed) {
        progress.state = DownloadState.probing;
        info = await probe(url, timeout: timeout, headers: requestHeaders);
        progress.total = info!.size;
        final resolve = nameFor;
        if (_forcedName == null && resolve != null) {
          _forcedName = resolve(_safeName(info!.filename));
        }

        if (info!.resumable && (info!.size ?? 0) > 0) {
          segments = planSegments(
            info!.size!,
            connectionsFor(info!.url, activeConnections, info!.size!),
          );
          // Preallocate so each worker can write straight into its own region
          // with no reassembly step at the end.
          final part = await File(partPath).create(recursive: true);
          final raf = await part.open(mode: FileMode.write);
          await raf.truncate(info!.size!);
          await raf.close();
          await _saveMeta();
        } else {
          segments = [];
        }
      }

      progress.state = DownloadState.running;

      if (segments.isNotEmpty) {
        handle = await File(partPath).open(mode: FileMode.append);

        // Checkpoint on a timer rather than per block: resume only needs to be
        // roughly current, and writing the sidecar on every chunk would cost
        // more than the bytes it saves.
        checkpoint = Timer.periodic(const Duration(seconds: 2), (_) {
          progress.segments = [for (final s in segments) (s.done, s.total)];
          unawaited(_saveMeta());
        });

        final pending = segments.where((s) => !s.complete).toList();
        await Future.wait([for (final s in pending) _worker(s, handle)]);

        checkpoint.cancel();
        progress.segments = [for (final s in segments) (s.done, s.total)];
      } else {
        await _singleStream();
      }

      if (_stop) {
        progress.state = DownloadState.paused;
        await _saveMeta();
        return;
      }

      final fatal = _fatal;
      if (fatal != null) {
        progress.state = DownloadState.error;
        progress.error = fatal;
        progress.speed = 0.0;
        await _saveMeta();
        return;
      }

      final incomplete = segments.where((s) => !s.complete).toList();
      if (incomplete.isNotEmpty) {
        progress.state = DownloadState.error;
        progress.error = _lastError ?? 'download incomplete';
        await _saveMeta();
        return;
      }

      await handle?.close();
      handle = null;

      await File(partPath).rename(targetPath);
      await File(metaPath).delete().catchError((_) => File(metaPath));

      progress.state = DownloadState.done;
      if (progress.total != null) progress.downloaded = progress.total!;
      progress.speed = 0.0;
    } catch (error) {
      progress.state = _stop ? DownloadState.paused : DownloadState.error;
      if (!_stop) progress.error = _describeError(error);
    } finally {
      checkpoint?.cancel();
      await handle?.close().catchError((_) {});
    }
  }

  Future<void> pause() async {
    _paused = true;
    _stop = true;
    progress.state = DownloadState.paused;
    progress.speed = 0.0;
    // Tear down in-flight sockets so a stalled read does not hold the pause up
    // for the full timeout.
    for (final client in List.of(_clients)) {
      client.close(force: true);
    }
    _clients.clear();
    await _saveMeta();
  }

  Future<void> resume() async {
    if (progress.state == DownloadState.running ||
        progress.state == DownloadState.done) {
      return;
    }
    await start();
  }

  /// Delete the partial file and its checkpoint.
  Future<void> discardPartial() async {
    for (final path in [partPath, metaPath]) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // Nothing useful to do if the OS refuses; the file is already orphaned.
      }
    }
  }
}
