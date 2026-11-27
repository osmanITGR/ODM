/// Tests that a download never adopts another download's resume data.
///
/// Resume data is keyed by URL, so two downloads of one link — the same file
/// fetched again after a reinstall, which then gets a "(2)" name — find the
/// same sidecar. Trusting it marks bytes as done that the new part file never
/// received, and the finished file is silently corrupt.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odm/engine/download_engine.dart';
import 'package:odm/engine/models.dart';
import 'package:path/path.dart' as p;

/// A file server that honours single-range requests, like a real CDN.
Future<HttpServer> _serveBytes(List<int> body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final response = request.response;
    response.headers.set('content-type', 'application/octet-stream');
    response.headers.set('accept-ranges', 'bytes');

    final range = RegExp(
      r'bytes=(\d+)-(\d*)',
    ).firstMatch(request.headers.value('range') ?? '');
    if (range == null) {
      response.contentLength = body.length;
      response.add(body);
    } else {
      final start = int.parse(range.group(1)!);
      final end = range.group(2)!.isEmpty
          ? body.length - 1
          : int.parse(range.group(2)!).clamp(0, body.length - 1);
      response.statusCode = HttpStatus.partialContent;
      response.headers.set('content-range', 'bytes $start-$end/${body.length}');
      response.contentLength = end - start + 1;
      response.add(body.sublist(start, end + 1));
    }
    await response.close();
  });
  return server;
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('odm_resume');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test(
    'a renamed download ignores resume data recorded for another name',
    () async {
      final body = List<int>.generate(64 * 1024, (i) => (i * 31 + 7) % 256);
      final server = await _serveBytes(body);
      addTearDown(() => server.close(force: true));
      final url = 'http://127.0.0.1:${server.port}/clip.bin';

      // What an earlier download of the same link left behind: a sidecar that
      // says every byte is done, recorded under the original name.
      final digest = sha256
          .convert(utf8.encode(url))
          .toString()
          .substring(0, 16);
      await File(p.join(dir.path, '.odm-$digest.json')).writeAsString(
        jsonEncode({
          'url': url,
          'final_url': url,
          'size': body.length,
          'filename': 'clip.bin',
          'segments': [
            [0, 0, body.length - 1, body.length],
          ],
        }),
      );
      // The new download's own part file exists at full size but is empty —
      // exactly what would be finalised if the stale sidecar were trusted.
      await File(
        p.join(dir.path, 'clip (2).bin.part'),
      ).writeAsBytes(List<int>.filled(body.length, 0));

      final download = Download(
        url: url,
        destDir: dir.path,
        connections: 2,
        filename: 'clip (2).bin',
      );
      await download.start();

      expect(download.progress.state, DownloadState.done);
      expect(await File(p.join(dir.path, 'clip (2).bin')).readAsBytes(), body);
    },
  );
}
