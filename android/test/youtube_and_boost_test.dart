/// Tests for the YouTube stream picker and the engine's speed features.
///
/// No network: YouTube's answers are built by hand, and the engine runs
/// against a server on the loopback interface.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:odm/engine/download_engine.dart';
import 'package:odm/engine/extractor.dart';
import 'package:odm/engine/models.dart';

/// Serves [body] with Range support; [refuseRanges] makes every ranged
/// request past the one-byte probe fail with that status.
Future<HttpServer> _serveFile(Uint8List body, {int? refuseRanges}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final response = request.response;
    final range = request.headers.value('range');
    final match = range == null
        ? null
        : RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
    if (match == null) {
      response.headers.contentLength = body.length;
      response.add(body);
      await response.close();
      return;
    }
    final start = int.parse(match.group(1)!);
    final end = match.group(2)!.isEmpty
        ? body.length - 1
        : int.parse(match.group(2)!).clamp(0, body.length - 1);
    final isProbe = start == 0 && end == 0;
    if (refuseRanges != null && !isProbe) {
      response.statusCode = refuseRanges;
      await response.close();
      return;
    }
    response.statusCode = 206;
    response.headers.set('content-type', 'application/octet-stream');
    response.headers.set('content-range', 'bytes $start-$end/${body.length}');
    response.headers.contentLength = end - start + 1;
    response.add(body.sublist(start, end + 1));
    await response.close();
  });
  return server;
}

Uint8List _pattern(int size) =>
    Uint8List.fromList(List.generate(size, (i) => (i * 31 + 7) % 251));

void main() {
  group('youTubeVideoId', () {
    test('reads every link shape YouTube shares', () {
      const id = 'dQw4w9WgXcQ';
      for (final url in [
        'https://www.youtube.com/watch?v=$id',
        'https://m.youtube.com/watch?v=$id&feature=share',
        'https://youtu.be/$id?si=AbCdEf123',
        'https://www.youtube.com/shorts/$id?feature=share',
        'https://www.youtube.com/embed/$id',
        'https://www.youtube.com/live/$id',
        'https://music.youtube.com/watch?v=$id&list=RD',
      ]) {
        expect(youTubeVideoId(url), id, reason: url);
      }
    });

    test('rejects links that carry no video', () {
      expect(youTubeVideoId('https://www.youtube.com/'), isNull);
      expect(youTubeVideoId('https://www.youtube.com/@channel'), isNull);
      expect(youTubeVideoId('https://youtu.be/short'), isNull);
    });
  });

  group('youTubeFormats', () {
    Map<String, dynamic> fmt(
      int itag,
      String mime, {
      int? width,
      int? height,
      Map<String, dynamic> extra = const {},
    }) => {
      'itag': itag,
      'url': 'https://rr1.googlevideo.com/videoplayback?itag=$itag',
      'mimeType': mime,
      'width': ?width,
      'height': ?height,
      'contentLength': '1000',
      ...extra,
    };

    final streaming = {
      'formats': [
        fmt(
          18,
          'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
          width: 640,
          height: 360,
        ),
      ],
      'adaptiveFormats': [
        fmt(137, 'video/mp4; codecs="avc1.640028"', width: 1920, height: 1080),
        fmt(248, 'video/webm; codecs="vp9"', width: 1920, height: 1080),
        fmt(
          399,
          'video/mp4; codecs="av01.0.08M.08"',
          width: 1920,
          height: 1080,
        ),
        fmt(140, 'audio/mp4; codecs="mp4a.40.2"'),
        fmt(251, 'audio/webm; codecs="opus"'),
        fmt(141, 'audio/mp4; codecs="mp4a.40.2"', extra: {'isDrc': true}),
        fmt(
          139,
          'audio/mp4; codecs="mp4a.40.5"',
          extra: {
            'audioTrack': {'audioIsDefault': false},
          },
        ),
        {'itag': 136, 'mimeType': 'video/mp4; codecs="avc1.4d401f"'},
      ],
    };

    final formats = youTubeFormats(streaming, userAgent: 'UA');
    final ids = formats.map((f) => f.formatId).toSet();

    test('keeps only streams the phone can join into an MP4', () {
      expect(ids, {'18', '137', '140'});
    });

    test('names audio m4a rather than mp4', () {
      expect(formats.firstWhere((f) => f.formatId == '140').ext, 'm4a');
    });

    test('a combined stream counts as complete', () {
      expect(formats.firstWhere((f) => f.formatId == '18').isComplete, isTrue);
    });

    test('a vertical video is named after its short side', () {
      final shorts = youTubeFormats({
        'adaptiveFormats': [
          fmt(
            137,
            'video/mp4; codecs="avc1.640028"',
            width: 1080,
            height: 1920,
          ),
        ],
      }, userAgent: 'UA');
      expect(shorts.single.height, 1080);
    });

    test('carries the client user agent to the download', () {
      expect(formats.first.headers['User-Agent'], 'UA');
    });
  });

  group('requestCapFor', () {
    test('caps YouTube CDN requests', () {
      expect(
        requestCapFor('https://rr3---sn-abc.googlevideo.com/videoplayback'),
        throttledRequestBytes,
      );
    });

    test('leaves other hosts alone', () {
      expect(requestCapFor('https://example.com/file.zip'), isNull);
      expect(requestCapFor('https://googlevideo.com.evil.net/x'), isNull);
    });
  });

  group('connectionsFor', () {
    const cdn = 'https://rr3---sn-abc.googlevideo.com/videoplayback';
    const mb = 1024 * 1024;

    test('gives a small YouTube track one connection', () {
      expect(connectionsFor(cdn, 8, 9 * mb), 1);
    });

    test('caps a large YouTube file', () {
      expect(connectionsFor(cdn, 16, 500 * mb), throttledHostConnections);
    });

    test('never exceeds what the settings ask for', () {
      expect(connectionsFor(cdn, 2, 500 * mb), 2);
    });

    test('leaves other hosts at the setting', () {
      expect(connectionsFor('https://example.com/a.zip', 16, 9 * mb), 16);
    });
  });

  group('Download', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('odm_boost_test');
    });
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('a segmented download arrives byte for byte', () async {
      final body = _pattern(5 * 1024 * 1024 + 123);
      final server = await _serveFile(body);
      addTearDown(() => server.close(force: true));

      final download = Download(
        url: 'http://127.0.0.1:${server.port}/file.bin',
        destDir: dir.path,
        connections: 4,
      );
      await download.start();

      expect(download.progress.state, DownloadState.done);
      expect(await File(download.targetPath).readAsBytes(), body);
    });

    test('a refused link ends in error instead of retrying forever', () async {
      final server = await _serveFile(
        _pattern(4 * 1024 * 1024),
        refuseRanges: 403,
      );
      addTearDown(() => server.close(force: true));

      final download = Download(
        url: 'http://127.0.0.1:${server.port}/expired.bin',
        destDir: dir.path,
        connections: 2,
      );
      await download.start().timeout(const Duration(seconds: 40));

      expect(download.progress.state, DownloadState.error);
      expect(download.progress.error, contains('403'));
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
