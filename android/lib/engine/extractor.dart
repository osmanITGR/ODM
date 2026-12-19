/// Resolve a page URL into downloadable media streams.
///
/// The Windows build hands this job to yt-dlp. Android cannot run it without
/// embedding a Python runtime, so extraction happens here: site-specific
/// readers for the hosts people actually share from, then a generic reader
/// that scrapes embedded players and meta tags, then a last check for whether
/// the URL is simply a direct media file.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../store_build.dart';
import 'download_engine.dart' show probe;
import 'video_models.dart';

/// A desktop UA gets the full-quality player markup; the mobile site often
/// serves a stripped-down one with only low bitrates.
const String _browserUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36';

/// What a real desktop Chrome navigation sends.
///
/// Sites that gate their markup check more than the user agent. Facebook in
/// particular returns a stripped page with no playback URLs unless Accept
/// lists the image types a browser would take.
const Map<String, String> _browserHeaders = {
  'user-agent': _browserUa,
  'accept':
      'text/html,application/xhtml+xml,application/xml;q=0.9,'
      'image/avif,image/webp,image/apng,*/*;q=0.8',
  'accept-language': 'en-US,en;q=0.9',
  'upgrade-insecure-requests': '1',
  'sec-fetch-dest': 'document',
  'sec-fetch-mode': 'navigate',
  'sec-fetch-site': 'none',
  'sec-fetch-user': '?1',
  'cache-control': 'max-age=0',
};

const Set<String> _mediaExtensions = {
  'mp4',
  'mkv',
  'webm',
  'avi',
  'mov',
  'flv',
  'm4v',
  '3gp',
  'ts',
  'mpg',
  'mpeg',
  'mp3',
  'm4a',
  'aac',
  'ogg',
  'opus',
  'wav',
  'flac',
  'wma',
};

/// True when the URL points straight at a media file rather than a page.
bool isDirectMedia(String url) {
  try {
    final ext = p
        .extension(Uri.parse(url).path)
        .replaceFirst('.', '')
        .toLowerCase();
    return _mediaExtensions.contains(ext);
  } catch (_) {
    return false;
  }
}

/// Cheap check for whether a URL is worth handing to the extractor.
bool isMediaPage(String url) {
  final lower = url.toLowerCase();
  if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
    return false;
  }
  if (isDirectMedia(url)) return false;

  const hosts = [
    'youtube.com',
    'youtu.be',
    'facebook.com',
    'fb.watch',
    'fb.com',
    'instagram.com',
    'instagr.am',
    'tiktok.com',
    'twitter.com',
    'x.com',
    'vimeo.com',
    'dailymotion.com',
    'dai.ly',
    'reddit.com',
    'redd.it',
    'twitch.tv',
    'pinterest.com',
    'pin.it',
    'linkedin.com',
    'snapchat.com',
    'tumblr.com',
    'soundcloud.com',
    'bilibili.com',
    'ok.ru',
    'vk.com',
    'rumble.com',
    'odysee.com',
    'streamable.com',
    'imgur.com',
    'likee.video',
    'threads.net',
    'kuaishou.com',
    'weibo.com',
    'douyin.com',
  ];
  try {
    final host = Uri.parse(url).host.toLowerCase().replaceFirst('www.', '');
    return hosts.any((h) => host == h || host.endsWith('.$h'));
  } catch (_) {
    return false;
  }
}

/// Resolve [url] into its media formats without downloading any of them.
Future<MediaInfo> extract(
  String url, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final normalised = _normaliseUrl(url);

  // A direct file link needs no extractor at all — probe it and present the
  // one stream it is.
  if (isDirectMedia(normalised)) {
    return _directMediaInfo(normalised, timeout: timeout);
  }

  final host = _hostOf(normalised);

  if (host.contains('youtube.com') || host.contains('youtu.be')) {
    if (storeBuild) {
      throw ExtractorException(
        'Downloading from YouTube is not supported in this version of ODM.',
        isUnsupported: true,
      );
    }
    return _extractYouTube(normalised, timeout: timeout);
  }

  if (_isTwitterHost(host)) {
    return _extractTwitter(normalised, timeout: timeout);
  }

  final page = await _fetchPage(normalised, timeout: timeout);
  // A short link (vt.tiktok.com, fb.watch) is only identified once it has
  // been followed, so the site is decided from where the page really is.
  final pageHost = _hostOf(page.url.toString());

  if (pageHost.contains('tiktok.com')) {
    return _extractTikTok(page, timeout: timeout);
  }

  final generic = _extractFromMarkup(page.url.toString(), page.body, pageHost);
  if (generic != null) {
    // Pages often name URLs that are not the video itself: Vimeo's og:video
    // is its HTML player, and some CDNs refuse a link without a session.
    // Queuing either would save a web page, or stall at 0%, so only the ones
    // that really serve media are kept.
    final working = await _keepWorking(generic.formats, timeout: timeout);
    if (working.isNotEmpty) return generic.withFormats(working);
    throw ExtractorException(_noVideoMessage(pageHost), isUnsupported: true);
  }

  // The page may itself be a redirect to a media file (many short links are).
  try {
    final info = await probe(normalised, timeout: timeout);
    if (isDirectMedia(info.url) || _looksLikeMedia(info.filename)) {
      return await _directMediaInfo(info.url, timeout: timeout);
    }
  } on Exception {
    // Fall through to the unsupported message below.
  }

  throw ExtractorException(_noVideoMessage(host), isUnsupported: true);
}

/// Explain a failed extraction in terms of what the user can do about it.
String _noVideoMessage(String host) {
  if (host.contains('facebook') || host.contains('fb.')) {
    return 'No video was found on this Facebook page. Private posts, and '
        'videos in groups you must be logged in to see, cannot be '
        'downloaded.';
  }
  if (host.contains('instagram')) {
    return 'Instagram did not share the video in this post with ODM. '
        'Instagram now hides most videos from anyone who is not signed in, '
        'even on public accounts.';
  }
  if (host.contains('reddit') || host.contains('redd.it')) {
    return 'Reddit now asks visitors to sign in before it shows a post, so '
        'ODM cannot reach this video.';
  }
  if (host.contains('vimeo')) {
    return 'Vimeo only streams this video in small pieces and does not offer '
        'it as one file, so ODM cannot download it.';
  }
  if (host.contains('dailymotion') ||
      host.contains('dai.ly') ||
      host.contains('soundcloud')) {
    return 'This site only streams its media in small pieces and does not '
        'offer it as one file, so ODM cannot download it.';
  }
  return 'Could not find a downloadable video on this page. It may be '
      'private, region-locked, or the site may have changed.';
}

String _normaliseUrl(String url) {
  var cleaned = url.trim();
  if (!cleaned.startsWith('http://') && !cleaned.startsWith('https://')) {
    cleaned = 'https://$cleaned';
  }
  return cleaned;
}

String _hostOf(String url) {
  try {
    return Uri.parse(url).host.toLowerCase().replaceFirst('www.', '');
  } catch (_) {
    return '';
  }
}

bool _looksLikeMedia(String filename) {
  final ext = p.extension(filename).replaceFirst('.', '').toLowerCase();
  return _mediaExtensions.contains(ext);
}

/// Build a one-format MediaInfo for a URL that is already a media file.
Future<MediaInfo> _directMediaInfo(
  String url, {
  required Duration timeout,
}) async {
  int? size;
  var filename = p.basename(Uri.parse(url).path);
  try {
    final info = await probe(url, timeout: timeout);
    size = info.size;
    if (info.filename.isNotEmpty) filename = info.filename;
  } on Exception {
    // A probe failure is not fatal here: the engine will probe again when the
    // download starts, and the user still gets a usable entry now.
  }

  final ext = p.extension(filename).replaceFirst('.', '').toLowerCase();
  final isAudio = {
    'mp3',
    'm4a',
    'aac',
    'ogg',
    'opus',
    'wav',
    'flac',
    'wma',
  }.contains(ext);

  return MediaInfo(
    title: safeTitle(p.basenameWithoutExtension(filename)),
    webpageUrl: url,
    formats: [
      MediaFormat(
        formatId: 'direct',
        url: url,
        ext: ext.isEmpty ? 'mp4' : ext,
        label: isAudio ? 'Audio ($ext)' : 'Original ($ext)',
        filesize: size,
        vcodec: isAudio ? 'none' : 'unknown',
        acodec: 'unknown',
      ),
    ],
  );
}

/// A fetched page, with where it ended up and the cookies it handed out.
class _Page {
  _Page(this.body, this.url, this.cookies);

  final String body;

  /// The address after every redirect: a short link's real page.
  final Uri url;

  /// Session cookies set along the way. TikTok's video CDN refuses its own
  /// playback URLs (403) unless they come back with the request.
  final Map<String, String> cookies;

  String get cookieHeader =>
      cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// Whether two hosts belong to the same site, so a cookie set by one may be
/// sent to the other on a redirect. A cookie never follows a redirect off to
/// an unrelated site.
bool _sameSite(String a, String b) {
  String site(String host) {
    final parts = host.split('.');
    return parts.length <= 2 ? host : parts.sublist(parts.length - 2).join('.');
  }

  return site(a) == site(b);
}

Future<_Page> _fetchPage(
  String url, {
  required Duration timeout,
  Map<String, String> extraHeaders = const {},
}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = _browserUa;
  try {
    var target = Uri.parse(url);
    final cookies = <String, String>{};
    HttpClientResponse response;

    // Redirects are followed here rather than by HttpClient, which would drop
    // the cookies set by every hop but the last. A share link such as
    // vt.tiktok.com sets the session on its way to the real page.
    for (var hops = 0; ; hops++) {
      final request = await client.getUrl(target).timeout(timeout);
      request.followRedirects = false;
      // Facebook serves two different pages for the same URL and decides
      // which by how closely the request resembles a real browser. Without
      // the image types in Accept it returns a ~460 KB shell with no playback
      // URLs in it; with them, the full ~950 KB page. The rest of these
      // headers are sent for the same reason — this set is what a desktop
      // Chrome navigation actually looks like.
      _browserHeaders.forEach(request.headers.set);
      extraHeaders.forEach(request.headers.set);
      if (cookies.isNotEmpty) {
        request.headers.set(
          'cookie',
          cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
        );
      }

      response = await request.close().timeout(timeout);
      for (final cookie in response.cookies) {
        cookies[cookie.name] = cookie.value;
      }

      final location = response.headers.value('location');
      if (!response.isRedirect || location == null || hops >= 10) break;
      await response.drain<void>().timeout(timeout, onTimeout: () {});
      final next = target.resolve(location);
      if (!_sameSite(target.host, next.host)) cookies.clear();
      target = next;
    }

    if (response.statusCode >= 400) {
      throw ExtractorException(
        'The page could not be opened (HTTP ${response.statusCode}). '
        'It may be private or region-locked.',
      );
    }

    // A link to a zip, an image or an installer lands here too. Decoding its
    // bytes as text fails with a FormatException that means nothing to the
    // user, so recognise it from the headers and say it is a file.
    final type = response.headers.contentType;
    if (type != null && !_isPageType(type)) {
      await response.drain<void>().timeout(timeout, onTimeout: () {});
      throw ExtractorException(
        'This link is a file, not a page.',
        isPlainFile: true,
      );
    }

    // Lenient: one stray byte in a page should not lose the whole page.
    final body = await response
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(timeout);
    return _Page(body, target, cookies);
  } on SocketException {
    throw ExtractorException('No internet connection.');
  } finally {
    client.close(force: true);
  }
}

/// Whether a response is something to read as markup or JSON, rather than a
/// file to download.
bool _isPageType(ContentType type) {
  final primary = type.primaryType.toLowerCase();
  final sub = type.subType.toLowerCase();
  return primary == 'text' ||
      sub.contains('html') ||
      sub.contains('xml') ||
      sub.contains('json') ||
      sub.contains('javascript');
}

// -------------------------------------------------------------------------
// Generic markup reader
// -------------------------------------------------------------------------

/// Pull media URLs out of a page's markup.
///
/// Covers Open Graph video tags, JSON-LD, bare <video>/<source> elements, and
/// the JSON blobs Facebook/Instagram/TikTok embed their playback URLs in.
MediaInfo? _extractFromMarkup(String pageUrl, String html, String host) {
  final title = _readTitle(html);
  final thumbnail = _readMeta(html, 'og:image');
  final formats = <MediaFormat>[];
  final seen = <String>{};

  void add(
    String rawUrl, {
    required String label,
    int? height,
    String vcodec = 'unknown',
    String acodec = 'unknown',
  }) {
    final url = _cleanUrl(rawUrl);
    if (url == null || !seen.add(url)) return;
    final ext = _extensionOf(url);
    formats.add(
      MediaFormat(
        formatId: 'gen${formats.length}',
        url: url,
        ext: ext,
        label: label,
        height: height,
        vcodec: vcodec,
        acodec: acodec,
        // The CDN checks Referer on most of these hosts.
        headers: {'Referer': pageUrl, 'User-Agent': _browserUa},
      ),
    );
  }

  // Facebook and Instagram ship their playback URLs in escaped JSON. Quality
  // is named in the key, which is the only reliable height hint available.
  for (final match in RegExp(
    r'"(playable_url_quality_hd|browser_native_hd_url|hd_src|playable_url|'
    r'browser_native_sd_url|sd_src|video_url|progressive_url)"\s*:\s*"([^"]+)"',
  ).allMatches(html)) {
    final key = match.group(1)!;
    final isHd = key.contains('hd') || key.contains('quality_hd');
    add(
      match.group(2)!,
      label: isHd ? 'HD (mp4)' : 'SD (mp4)',
      height: isHd ? 720 : 360,
    );
  }

  // TikTok's SIGI_STATE / universal data blob.
  for (final match in RegExp(
    r'"(playAddr|downloadAddr)"\s*:\s*"([^"]+)"',
  ).allMatches(html)) {
    add(
      match.group(2)!,
      label: match.group(1) == 'downloadAddr'
          ? 'Original (mp4)'
          : 'Playback (mp4)',
    );
  }

  // Open Graph — the most widely implemented signal of "this page is a video".
  for (final property in ['og:video:secure_url', 'og:video:url', 'og:video']) {
    final value = _readMeta(html, property);
    if (value != null) add(value, label: 'Video (${_extensionOf(value)})');
  }
  final twitterStream = _readMeta(html, 'twitter:player:stream');
  if (twitterStream != null) add(twitterStream, label: 'Stream (mp4)');

  // Bare HTML5 players. The attribute may be single- or double-quoted, so the
  // closing quote is matched by class rather than by backreference.
  for (final match in RegExp(
    '<(?:video|source|audio)[^>]+src\\s*=\\s*["\']([^"\']+)["\']',
    caseSensitive: false,
  ).allMatches(html)) {
    final url = match.group(1)!;
    if (url.startsWith('blob:') || url.startsWith('data:')) continue;
    add(_absolute(pageUrl, url), label: 'Embedded (${_extensionOf(url)})');
  }

  // JSON-LD contentUrl, used by news sites and most CMS video plugins.
  for (final match in RegExp(
    r'"contentUrl"\s*:\s*"([^"]+)"',
  ).allMatches(html)) {
    add(match.group(1)!, label: 'Content (${_extensionOf(match.group(1)!)})');
  }

  if (formats.isEmpty) return null;

  // Highest quality first, so the default pick is the best one.
  formats.sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));

  return MediaInfo(
    title: safeTitle(title ?? host),
    webpageUrl: pageUrl,
    formats: formats,
    thumbnail: thumbnail,
  );
}

String? _readMeta(String html, String property) {
  final patterns = [
    RegExp(
      '<meta[^>]+(?:property|name)=["\']${RegExp.escape(property)}["\'][^>]+content=["\']([^"\']+)["\']',
      caseSensitive: false,
    ),
    RegExp(
      '<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']${RegExp.escape(property)}["\']',
      caseSensitive: false,
    ),
  ];
  for (final pattern in patterns) {
    final match = pattern.firstMatch(html);
    if (match != null) return _unescapeHtml(match.group(1)!);
  }
  return null;
}

String? _readTitle(String html) {
  final og = _readMeta(html, 'og:title');
  if (og != null && og.trim().isNotEmpty) return og;
  final match = RegExp(
    r'<title[^>]*>([^<]+)</title>',
    caseSensitive: false,
  ).firstMatch(html);
  return match == null ? null : _unescapeHtml(match.group(1)!).trim();
}

/// Undo the escaping that survives in embedded JSON and HTML attributes, and
/// reject anything that is not a plain ranged-fetchable URL.
String? _cleanUrl(String raw) {
  var url = raw
      .replaceAll(r'\/', '/')
      .replaceAll(r'%', '%')
      .replaceAll(r'\\', r'\')
      .trim();
  url = _unescapeHtml(url);

  // Unicode escapes appear inside the JSON blobs Facebook and TikTok embed.
  url = url.replaceAllMapped(
    RegExp(r'\\u([0-9a-fA-F]{4})'),
    (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
  );

  if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
  // Fragmented playlists cannot be fetched as one ranged file.
  if (url.contains('.m3u8') || url.contains('.mpd')) return null;
  return url;
}

/// Decode HTML entities, numeric ones included: page titles arrive as
/// "Don&#x27;t eat me" and "views &#xb7; reactions".
String _unescapeHtml(String value) => value
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(
        m.group(2)!,
        radix: m.group(1)!.isEmpty ? 10 : 16,
      );
      return (code == null || code > 0x10FFFF)
          ? m.group(0)!
          : String.fromCharCode(code);
    })
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    // Last, so "&amp;lt;" becomes "&lt;" and is not decoded twice.
    .replaceAll('&amp;', '&');

String _absolute(String base, String maybeRelative) {
  if (maybeRelative.startsWith('http')) return maybeRelative;
  try {
    return Uri.parse(base).resolve(maybeRelative).toString();
  } catch (_) {
    return maybeRelative;
  }
}

String _extensionOf(String url) {
  try {
    final ext = p
        .extension(Uri.parse(url).path)
        .replaceFirst('.', '')
        .toLowerCase();
    return _mediaExtensions.contains(ext) ? ext : 'mp4';
  } catch (_) {
    return 'mp4';
  }
}

// -------------------------------------------------------------------------
// YouTube
// -------------------------------------------------------------------------

/// One InnerTube client identity: what ODM claims to be when asking YouTube
/// for a video's streams.
class _YouTubeClient {
  const _YouTubeClient({
    required this.name,
    required this.id,
    required this.version,
    required this.userAgent,
    this.extra = const {},
  });

  final String name;
  final int id;
  final String version;
  final String userAgent;
  final Map<String, Object> extra;

  Map<String, Object?> context(String? visitorData) => {
    'clientName': name,
    'clientVersion': version,
    ...extra,
    'hl': 'en',
    'gl': 'US',
    'visitorData': ?visitorData,
  };
}

/// Clients that hand out plain stream URLs, best first.
///
/// Every other client either scrambles its URLs with a signature that only
/// YouTube's player JavaScript can undo, or wants a proof-of-origin token that
/// only a real browser can mint. These three need neither — when they are sent
/// a visitor ID, which is the detail the old code missed: without one, YouTube
/// answers every request with "Sign in to confirm you're not a bot".
///
/// The list is ordered by what each one returns. VISIONOS gives every quality;
/// ANDROID_VR mostly does too, but its combined 360p stream is refused; ANDROID
/// is the last resort and only ever yields that combined 360p stream.
const List<_YouTubeClient> _youTubeClients = [
  _YouTubeClient(
    name: 'VISIONOS',
    id: 101,
    version: '1.02',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    extra: {
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
    },
  ),
  _YouTubeClient(
    name: 'ANDROID_VR',
    id: 28,
    version: '1.65.10',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; '
        'Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    extra: {
      'deviceMake': 'Oculus',
      'deviceModel': 'Quest 3',
      'androidSdkVersion': 32,
      'osName': 'Android',
      'osVersion': '12L',
    },
  ),
  _YouTubeClient(
    name: 'ANDROID',
    id: 3,
    version: '21.26.364',
    userAgent:
        'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
    extra: {'androidSdkVersion': 30, 'osName': 'Android', 'osVersion': '11'},
  ),
];

/// Resolve a YouTube link through the InnerTube player endpoint.
///
/// The watch page no longer carries usable stream URLs, so this asks the API
/// the apps themselves use. Each client in [_youTubeClients] is tried in turn,
/// and a client's answer is only accepted once one of its streams has actually
/// been opened: YouTube sometimes lists URLs that it then refuses with 403,
/// and queuing those is what left downloads stuck at 0%.
Future<MediaInfo> _extractYouTube(
  String url, {
  required Duration timeout,
}) async {
  final videoId = youTubeVideoId(url);
  if (videoId == null) {
    throw ExtractorException('That does not look like a YouTube video link.');
  }

  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final visitorData = await _youTubeVisitorData(client, timeout: timeout);

    ExtractorException? firstFailure;
    for (final yt in _youTubeClients) {
      try {
        final info = await _youTubePlayer(
          client,
          yt,
          videoId,
          visitorData: visitorData,
          timeout: timeout,
        );
        if (info != null) return info;
      } on ExtractorException catch (error) {
        // A private or removed video fails the same way on every client, so
        // the first client's explanation is the one worth showing.
        firstFailure ??= error;
      } on SocketException {
        throw ExtractorException('No internet connection.');
      } on TimeoutException {
        firstFailure ??= ExtractorException(
          'YouTube took too long to answer. Check the connection and try '
          'again.',
        );
      } on FormatException {
        firstFailure ??= ExtractorException(
          'YouTube returned an unreadable response.',
        );
      } on HttpException {
        // One client's endpoint failing says nothing about the next one.
      }
    }

    throw firstFailure ??
        ExtractorException(
          'YouTube did not return any downloadable streams for this video. '
          'It may be protected, members-only, or streamed live.',
        );
  } on SocketException {
    throw ExtractorException('No internet connection.');
  } finally {
    client.close(force: true);
  }
}

/// The anonymous visitor ID YouTube hands every new browser.
///
/// The service worker's config is a few KB and carries it, which beats
/// downloading the 1.5 MB watch page for one string. The watch page is the
/// fallback for when that endpoint moves.
Future<String?> _youTubeVisitorData(
  HttpClient client, {
  required Duration timeout,
}) async {
  for (final source in [
    'https://www.youtube.com/sw.js_data',
    'https://www.youtube.com/',
  ]) {
    try {
      final request = await client.getUrl(Uri.parse(source)).timeout(timeout);
      request.headers.set('user-agent', _browserUa);
      request.headers.set('accept-language', 'en-US,en;q=0.9');
      // Skips the EU cookie-consent interstitial, which has no config in it.
      request.cookies.add(Cookie('CONSENT', 'YES+cb'));
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(timeout);
      if (response.statusCode >= 400) continue;

      final match =
          RegExp(r'"VISITOR_DATA"\s*:\s*"([^"]+)"').firstMatch(body) ??
          // sw.js_data is positional JSON; the ID is the only value shaped
          // like this protobuf-in-base64.
          RegExp(r'"(Cg[A-Za-z0-9_\-]{10,}(?:%3D|=)*)"').firstMatch(body);
      final value = match?.group(1);
      if (value != null && value.isNotEmpty) {
        return Uri.decodeComponent(value);
      }
    } on Exception {
      // Try the next source; without any ID the clients are still asked.
    }
  }
  return null;
}

/// Ask one client for the video. Null means "this client could not help, try
/// the next one"; an exception means the video itself is unavailable.
Future<MediaInfo?> _youTubePlayer(
  HttpClient client,
  _YouTubeClient yt,
  String videoId, {
  required String? visitorData,
  required Duration timeout,
}) async {
  final request = await client
      .postUrl(
        Uri.parse(
          'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        ),
      )
      .timeout(timeout);
  request.headers.set('content-type', 'application/json');
  request.headers.set('user-agent', yt.userAgent);
  request.headers.set('origin', 'https://www.youtube.com');
  request.headers.set('x-youtube-client-name', '${yt.id}');
  request.headers.set('x-youtube-client-version', yt.version);
  if (visitorData != null) {
    request.headers.set('x-goog-visitor-id', visitorData);
  }
  request.write(
    jsonEncode({
      'videoId': videoId,
      'context': {'client': yt.context(visitorData)},
      'contentCheckOk': true,
      'racyCheckOk': true,
    }),
  );

  final response = await request.close().timeout(timeout);
  final body = await response.transform(utf8.decoder).join().timeout(timeout);
  if (response.statusCode >= 400) return null;
  final data = jsonDecode(body) as Map<String, dynamic>;

  final status = data['playabilityStatus'] as Map<String, dynamic>?;
  final playable = status?['status'] as String?;
  if (playable != null && playable != 'OK') {
    final reason = status?['reason'] as String?;
    // The bot check is about this client, not the video: the next one may
    // well be let through.
    if (_isBotCheck(reason)) return null;
    throw ExtractorException(_youTubeStatusMessage(playable, reason));
  }

  final formats = youTubeFormats(
    data['streamingData'] as Map<String, dynamic>? ?? const {},
    userAgent: yt.userAgent,
  );
  if (formats.isEmpty) return null;

  // Open the stream this video would actually be downloaded from. A client
  // whose URLs are refused is no better than one that returned none.
  final details = data['videoDetails'] as Map<String, dynamic>? ?? {};
  final seconds = int.tryParse('${details['lengthSeconds'] ?? ''}');
  final info = MediaInfo(
    title: safeTitle(details['title'] as String? ?? 'video'),
    webpageUrl: 'https://www.youtube.com/watch?v=$videoId',
    duration: seconds == null ? null : Duration(seconds: seconds),
    thumbnail: _youTubeThumbnail(details),
    uploader: details['author'] as String?,
    formats: formats,
  );
  final sample = info.plan().streams.first;
  if (!await _streamOpens(client, sample, timeout: timeout)) return null;
  return info;
}

bool _isBotCheck(String? reason) {
  final lower = reason?.toLowerCase() ?? '';
  return lower.contains('not a bot') || lower.contains('confirm you');
}

/// Whether a stream URL serves bytes, checked with a one-byte range request.
Future<bool> _streamOpens(
  HttpClient client,
  MediaFormat format, {
  required Duration timeout,
}) async {
  try {
    final request = await client.getUrl(Uri.parse(format.url)).timeout(timeout);
    format.headers.forEach(request.headers.set);
    request.headers.set('range', 'bytes=0-0');
    final response = await request.close().timeout(timeout);
    await response.drain<void>().timeout(timeout, onTimeout: () {});
    if (response.statusCode != 206 && response.statusCode != 200) {
      return false;
    }
    // A player or login page answers 200 too; saved, it is a "video" that is
    // really a few hundred KB of HTML.
    final type = response.headers.contentType;
    return type == null || !_isPageType(type);
  } on Exception {
    return false;
  }
}

/// The formats among [formats] whose URLs really serve media.
///
/// Checked together, a handful at most, so a page listing many renditions
/// does not cost one round trip each in turn.
Future<List<MediaFormat>> _keepWorking(
  List<MediaFormat> formats, {
  required Duration timeout,
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final candidates = formats.take(8).toList();
    final opens = await Future.wait(
      candidates.map((f) => _streamOpens(client, f, timeout: timeout)),
    );
    return [
      for (var i = 0; i < candidates.length; i++)
        if (opens[i]) candidates[i],
    ];
  } finally {
    client.close(force: true);
  }
}

// -------------------------------------------------------------------------
// TikTok
// -------------------------------------------------------------------------

/// Read a TikTok video page.
///
/// The page carries every rendition in its rehydration JSON. Their URLs are
/// tied to the session the page was served in: fetched without that
/// session's cookies, TikTok's CDN answers 403, which is why every TikTok
/// download used to fail even though a URL had been found.
/// Whether [body] is TikTok's interstitial browser check ("Please wait...")
/// rather than a video page.
bool isTikTokSecurityCheck(String body) =>
    body.contains('_wafchallengeid') ||
    (body.length < 4000 &&
        body.contains('Please wait...') &&
        !body.contains('__UNIVERSAL_DATA_FOR_REHYDRATION__'));

Future<MediaInfo> _extractTikTok(
  _Page page, {
  required Duration timeout,
}) async {
  final path = page.url.path;
  if (path.contains('/photo/')) {
    throw ExtractorException(
      'This TikTok is a photo post, not a video.',
      isUnsupported: true,
    );
  }
  if (!path.contains('/video/')) {
    // A share link whose video is gone lands on TikTok's home page.
    throw ExtractorException(
      'This TikTok link did not lead to a video. It may have expired, or '
      'the video may have been removed or made private.',
    );
  }

  if (isTikTokSecurityCheck(page.body)) {
    // Not the video page: TikTok sometimes answers a whole network with a
    // browser check for a while. Saying "private" here sent people chasing
    // the wrong cause.
    throw ExtractorException(
      'TikTok is showing a security check instead of the video right now. '
      'This usually passes on its own; please try again later.',
    );
  }

  final headers = {
    'Referer': page.url.toString(),
    'User-Agent': _browserUa,
    if (page.cookies.isNotEmpty) 'Cookie': page.cookieHeader,
  };

  final formats = <MediaFormat>[];
  String? title;
  String? thumbnail;
  String? uploader;
  Duration? duration;

  final item = _tikTokItem(page.body);
  if (item != null) {
    final video = item['video'] as Map<String, dynamic>? ?? const {};
    title = (item['desc'] as String?)?.trim();
    final author = item['author'];
    uploader = author is Map ? author['uniqueId'] as String? : null;
    thumbnail = video['cover'] as String?;
    final seconds = int.tryParse('${video['duration'] ?? ''}');
    if (seconds != null && seconds > 0) duration = Duration(seconds: seconds);

    final seen = <String>{};
    void add(String? url, {int? width, int? height, int? size, String? codec}) {
      if (url == null || !url.startsWith('http') || !seen.add(url)) return;
      // TikTok's own host in the list is a redirect page, not the file.
      if (Uri.tryParse(url)?.host == 'www.tiktok.com') return;
      final short = (width != null && height != null)
          ? math.min(width, height)
          : height;
      formats.add(
        MediaFormat(
          formatId: 'tt${formats.length}',
          url: url,
          ext: 'mp4',
          label: short != null ? '${short}p (mp4)' : 'Video (mp4)',
          height: short,
          filesize: size,
          vcodec: codec ?? 'h264',
          acodec: 'aac',
          headers: headers,
        ),
      );
    }

    // H.264 first: it plays everywhere. HEVC renditions are kept only for
    // videos that have nothing else, since older phones cannot play them.
    final renditions = (video['bitrateInfo'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    for (final wantH264 in [true, false]) {
      if (!wantH264 && formats.isNotEmpty) break;
      for (final rendition in renditions) {
        final codec = '${rendition['CodecType'] ?? ''}'.toLowerCase();
        if ((codec == 'h264') != wantH264) continue;
        if (codec.contains('bytevc2')) continue; // TikTok's own, unplayable
        final play = rendition['PlayAddr'] as Map<String, dynamic>? ?? {};
        for (final url in (play['UrlList'] as List? ?? const [])) {
          add(
            '$url',
            width: int.tryParse('${play['Width'] ?? ''}'),
            height: int.tryParse('${play['Height'] ?? ''}'),
            size: int.tryParse('${play['DataSize'] ?? ''}'),
            codec: wantH264 ? 'h264' : 'hevc',
          );
        }
      }
    }
    add(
      video['playAddr'] as String?,
      width: int.tryParse('${video['width'] ?? ''}'),
      height: int.tryParse('${video['height'] ?? ''}'),
    );
  } else {
    // Older page layout: the URLs are loose in a JSON blob.
    final generic = _extractFromMarkup(page.url.toString(), page.body, '');
    for (final f in generic?.formats ?? const <MediaFormat>[]) {
      formats.add(
        MediaFormat(
          formatId: f.formatId,
          url: f.url,
          ext: f.ext,
          label: f.label,
          height: f.height,
          vcodec: f.vcodec,
          acodec: f.acodec,
          headers: headers,
        ),
      );
    }
    title = _readTitle(page.body);
    thumbnail = _readMeta(page.body, 'og:image');
  }

  // Biggest first at each height: the highest bitrate is the best copy.
  formats.sort((a, b) {
    final byHeight = (b.height ?? 0).compareTo(a.height ?? 0);
    if (byHeight != 0) return byHeight;
    return (b.filesize ?? 0).compareTo(a.filesize ?? 0);
  });

  final working = await _keepWorking(formats, timeout: timeout);
  if (working.isEmpty) {
    throw ExtractorException(
      'TikTok did not let ODM download this video. It may be private, '
      'age-restricted, or not available in your country.',
    );
  }

  return MediaInfo(
    title: safeTitle(
      (title == null || title.isEmpty)
          ? 'TikTok ${uploader ?? 'video'}'
          : title,
    ),
    webpageUrl: page.url.toString(),
    formats: working,
    thumbnail: thumbnail,
    uploader: uploader,
    duration: duration,
  );
}

/// The video's record from TikTok's rehydration JSON, or null when the page
/// has none. Throws when TikTok says the video itself is unavailable.
Map<String, dynamic>? _tikTokItem(String html) {
  final match = RegExp(
    r'<script[^>]+id="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  if (match == null) return null;

  Map<String, dynamic> data;
  try {
    data = jsonDecode(match.group(1)!) as Map<String, dynamic>;
  } on FormatException {
    return null;
  }
  final scope = data['__DEFAULT_SCOPE__'] as Map<String, dynamic>? ?? {};
  final detail = scope['webapp.video-detail'] as Map<String, dynamic>?;
  if (detail == null) return null;

  final item =
      (detail['itemInfo'] as Map<String, dynamic>?)?['itemStruct']
          as Map<String, dynamic>?;
  if (item != null && item['video'] is Map) return item;

  final status = int.tryParse('${detail['statusCode'] ?? ''}') ?? 0;
  if (status != 0) {
    throw ExtractorException(switch (status) {
      10216 || 10222 => 'This TikTok video is private.',
      10204 => 'This TikTok video was removed or does not exist.',
      _ =>
        'TikTok will not show this video (code $status). It may be '
            'private, removed, or not available in your country.',
    });
  }
  return null;
}

// -------------------------------------------------------------------------
// X (Twitter)
// -------------------------------------------------------------------------

bool _isTwitterHost(String host) =>
    host == 'x.com' ||
    host.endsWith('.x.com') ||
    host == 'twitter.com' ||
    host.endsWith('.twitter.com');

/// Read an X post's video through the embed API.
///
/// x.com itself is a script-only app with no media in its markup. The API
/// behind embedded posts on other sites is public, and lists each video's
/// MP4 renditions directly.
Future<MediaInfo> _extractTwitter(
  String url, {
  required Duration timeout,
}) async {
  final id = RegExp(r'/status(?:es)?/(\d+)').firstMatch(url)?.group(1);
  if (id == null) {
    throw ExtractorException(
      'That does not look like a link to an X post. Open the post itself '
      'and share its link.',
    );
  }

  final client = HttpClient()..connectionTimeout = timeout;
  Map<String, dynamic> data;
  try {
    final request = await client
        .getUrl(
          Uri.https('cdn.syndication.twimg.com', '/tweet-result', {
            'id': id,
            'token': _twitterToken(id),
            'lang': 'en',
          }),
        )
        .timeout(timeout);
    request.headers.set('user-agent', _browserUa);
    final response = await request.close().timeout(timeout);
    final body = await response
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(timeout);
    if (response.statusCode == 404) {
      throw ExtractorException(
        'This X post was not found. It may have been deleted, or the account '
        'may be protected.',
      );
    }
    if (response.statusCode >= 400) {
      throw ExtractorException(
        'X refused the request (HTTP ${response.statusCode}). Try again in a '
        'minute.',
      );
    }
    data = jsonDecode(body) as Map<String, dynamic>;
  } on SocketException {
    throw ExtractorException('No internet connection.');
  } on FormatException {
    throw ExtractorException('X returned an unreadable response.');
  } finally {
    client.close(force: true);
  }

  if (data['__typename'] == 'TweetTombstone') {
    throw ExtractorException(
      'X hides this post from visitors who are not signed in, so ODM cannot '
      'read it.',
    );
  }

  // The video may be in the post itself or in the post it quotes.
  final media = [
    ...(data['mediaDetails'] as List? ?? const []),
    ...((data['quoted_tweet'] as Map?)?['mediaDetails'] as List? ?? const []),
  ].whereType<Map<String, dynamic>>();

  final formats = <MediaFormat>[];
  String? thumbnail;
  Duration? duration;
  for (final item in media) {
    final info = item['video_info'] as Map<String, dynamic>?;
    if (info == null) continue;
    thumbnail ??= item['media_url_https'] as String?;
    final millis = info['duration_millis'] as int?;
    if (millis != null) duration ??= Duration(milliseconds: millis);

    for (final variant
        in (info['variants'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()) {
      if (variant['content_type'] != 'video/mp4') continue; // skip HLS
      final link = variant['url'] as String?;
      if (link == null) continue;
      final size = RegExp(r'/(\d+)x(\d+)/').firstMatch(link);
      final height = size == null
          ? null
          : math.min(int.parse(size.group(1)!), int.parse(size.group(2)!));
      final bitrate = variant['bitrate'] as int?;
      formats.add(
        MediaFormat(
          formatId: 'x${formats.length}',
          url: link,
          ext: 'mp4',
          label: height != null
              ? '${height}p (mp4)'
              : bitrate != null
              ? '${(bitrate / 1000).round()}k (mp4)'
              : 'Video (mp4)',
          height: height,
          vcodec: 'h264',
          // Animated GIFs are silent; a real video carries AAC.
          acodec: item['type'] == 'animated_gif' ? 'none' : 'aac',
        ),
      );
    }
    // One post can hold several videos; the first is the one people mean.
    if (formats.isNotEmpty) break;
  }

  if (formats.isEmpty) {
    throw ExtractorException('This X post has no video in it.');
  }
  formats.sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));

  final user = data['user'] as Map<String, dynamic>?;
  final text = (data['text'] as String? ?? '')
      .replaceAll(RegExp(r'https://t\.co/\S+'), '')
      .trim();
  return MediaInfo(
    title: safeTitle(text.isNotEmpty ? _unescapeHtml(text) : 'X video $id'),
    webpageUrl: 'https://x.com/i/status/$id',
    formats: formats,
    thumbnail: thumbnail,
    uploader: user?['screen_name'] as String?,
    duration: duration,
  );
}

/// The token the embed API asks for, as X's own embed script derives it:
/// `((id / 1e15) * PI).toString(36)` with every '0' and '.' removed.
String _twitterToken(String id) {
  final value = (double.parse(id) / 1e15) * math.pi;
  final whole = value.floor();
  final digits = StringBuffer(whole.toRadixString(36));
  var fraction = value - whole;
  for (var i = 0; i < 11 && fraction > 0; i++) {
    fraction *= 36;
    final digit = fraction.floor();
    digits.write(digit.toRadixString(36));
    fraction -= digit;
  }
  return digits.toString().replaceAll('0', '');
}

/// Turn a player response's streamingData into the formats ODM can use.
///
/// Public for the tests. Three kinds of stream are dropped on purpose:
///  * ones that need decrypting or stitching from numbered fragments (DRM,
///    "OTF" live-style streams), which one ranged file cannot hold;
///  * dubbed and dynamic-range-compressed audio, which duplicate the
///    original track and would otherwise be picked for being larger;
///  * VP9, AV1 and Opus. The video and audio halves are joined on the phone
///    by Android's MediaMuxer into an MP4, and MP4 there means H.264 and AAC.
///    Offering a 4K VP9 stream would only fail at the joining step, after the
///    whole thing had been downloaded.
List<MediaFormat> youTubeFormats(
  Map<String, dynamic> streaming, {
  required String userAgent,
}) {
  final raw = <Map<String, dynamic>>[
    ...(streaming['formats'] as List? ?? const []).cast(),
    ...(streaming['adaptiveFormats'] as List? ?? const []).cast(),
  ];

  final formats = <MediaFormat>[];
  for (final entry in raw) {
    final streamUrl = entry['url'] as String?;
    // A ciphered stream needs the player's JS to unscramble; skip it rather
    // than queue a download that would 403.
    if (streamUrl == null || streamUrl.isEmpty) continue;
    if (entry['drmFamilies'] != null) continue;
    if (entry['type'] == 'FORMAT_STREAM_TYPE_OTF') continue;
    if (entry['isDrc'] == true) continue;
    final track = entry['audioTrack'] as Map<String, dynamic>?;
    if (track != null && track['audioIsDefault'] == false) continue;

    final mime = (entry['mimeType'] as String?) ?? '';
    final codecs = _codecsOf(mime);
    final isVideo = mime.startsWith('video/');
    final isAudio = mime.startsWith('audio/');
    if (!isVideo && !isAudio) continue;

    final videoCodec = isVideo ? codecs.first : 'none';
    // A video/ mime with two codecs is a combined stream with its own audio.
    final audioCodec = isAudio
        ? codecs.first
        : (codecs.length > 1 ? codecs[1] : 'none');

    if (isVideo && !_muxableVideo(videoCodec)) continue;
    if (audioCodec != 'none' && !audioCodec.startsWith('mp4a')) continue;

    // Quality is named after the short side, so a 1080x1920 Short is
    // "1080p" like any other phone-recorded 1080p clip.
    final width = entry['width'] as int?;
    final tall = entry['height'] as int?;
    final height = (width != null && tall != null)
        ? math.min(width, tall)
        : tall;
    final ext = isAudio ? 'm4a' : 'mp4';

    String label;
    if (isVideo && height != null) {
      label = '${height}p ($ext)';
      final fps = entry['fps'] as int?;
      if (fps != null && fps > 30) label = '${height}p$fps ($ext)';
    } else if (isAudio) {
      final bitrate = entry['bitrate'] as int?;
      label = bitrate != null
          ? 'Audio ${(bitrate / 1000).round()}k ($ext)'
          : 'Audio ($ext)';
    } else {
      label = entry['qualityLabel'] as String? ?? 'Stream ($ext)';
    }

    formats.add(
      MediaFormat(
        formatId: '${entry['itag'] ?? formats.length}',
        url: streamUrl,
        ext: ext,
        label: label,
        filesize: int.tryParse('${entry['contentLength'] ?? ''}'),
        height: isVideo ? height : null,
        vcodec: videoCodec,
        acodec: audioCodec,
        // The stream URL is bound to the client that asked for it; the CDN
        // is more forgiving when the download looks like that same client.
        headers: {'User-Agent': userAgent},
      ),
    );
  }
  return formats;
}

/// Video codecs MediaMuxer writes into MP4 on every Android version ODM runs
/// on: H.264 (avc1) and HEVC (hev1/hvc1).
bool _muxableVideo(String codec) =>
    codec.startsWith('avc1') ||
    codec.startsWith('hev1') ||
    codec.startsWith('hvc1');

List<String> _codecsOf(String mime) {
  final match = RegExp(r'codecs="([^"]+)"').firstMatch(mime);
  if (match == null) return const ['unknown'];
  return match.group(1)!.split(',').map((c) => c.trim()).toList();
}

String _youTubeStatusMessage(String status, String? reason) {
  switch (status) {
    case 'LOGIN_REQUIRED':
      return 'This video is private or age-restricted, so it cannot be '
          'downloaded without signing in.';
    case 'UNPLAYABLE':
      return reason ?? 'YouTube will not play this video here.';
    case 'LIVE_STREAM_OFFLINE':
      return 'This is a live stream and cannot be downloaded.';
    case 'ERROR':
      return reason ?? 'This video is unavailable.';
    default:
      return reason ?? 'YouTube refused this video ($status).';
  }
}

String? _youTubeThumbnail(Map<String, dynamic> details) {
  final thumbnails =
      (details['thumbnail'] as Map<String, dynamic>?)?['thumbnails'] as List?;
  if (thumbnails == null || thumbnails.isEmpty) return null;
  return (thumbnails.last as Map<String, dynamic>)['url'] as String?;
}

/// The 11-character ID in any of the link shapes YouTube shares.
///
/// watch?v=, youtu.be/, /shorts/, /embed/, /live/, /v/, and music.youtube.com
/// all carry it; anything that does not look like an ID is rejected here
/// rather than sent to the API to fail there.
String? youTubeVideoId(String url) {
  final idShape = RegExp(r'^[A-Za-z0-9_-]{11}$');
  String? accept(String? candidate) =>
      candidate != null && idShape.hasMatch(candidate) ? candidate : null;

  try {
    final uri = Uri.parse(url.trim());
    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
      return segments.isEmpty ? null : accept(segments.first);
    }
    final v = accept(uri.queryParameters['v']);
    if (v != null) return v;
    for (final prefix in ['shorts', 'embed', 'live', 'v', 'e']) {
      final index = segments.indexOf(prefix);
      if (index != -1 && index + 1 < segments.length) {
        return accept(segments[index + 1]);
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}
