import 'dart:convert';

import 'package:http/http.dart' as http;

import '../functions/video_utils.dart';
import 'common.dart';

/// One stream offered by the PlavioHD Stremio addon
/// (https://hd.plavio.site, manifest id `community.plaviohd`).
///
/// The addon is a plain HTTP Stremio addon: its `/stream/{type}/{id}.json`
/// endpoint returns direct stream URLs, so no plugin runtime is needed to
/// use it. The two `.cs3` CloudStream extensions the user also named
/// (HDhub4u, MoviesDrive) are compiled Android DEX plugins and cannot run
/// in this Flutter app — but PlavioHD aggregates both of them (they are in
/// its "multi" source list), so their streams still reach the player
/// through this endpoint.
class PlavioStream {
  const PlavioStream({
    required this.url,
    required this.name,
    required this.title,
    this.headers,
  });

  /// Direct file URL. The addon's `/extract/` proxy URL is unwrapped to
  /// the file it redirects to (see [PlavioHd._directFileUrl]) so the
  /// player can seek with `Range` requests; non-proxy URLs are unchanged.
  final String url;

  /// Addon display name, e.g. "The Shawshank Redemption 1994 MoviesHunt
  /// 2160p" — title, year, source, quality.
  final String name;

  /// Addon display detail, e.g. "4K · Hindi, English · 16.8 GB".
  final String title;

  /// Per-stream request headers from `behaviorHints.proxyHeaders.request`
  /// (User-Agent / Referer), when the addon supplies them.
  final Map<String, String>? headers;

  /// Vertical resolution from the name/title, e.g. "2160p". Falls back to
  /// the same "unknown quality" label the provider links use.
  String get quality {
    final height = VideoUtils.videoQualityHeight('$name $title');
    return height == null ? 'unknown quality' : '${height}p';
  }

  /// Source label parsed from the name — the word before the quality,
  /// e.g. "MoviesHunt". Used as the link's server so same-quality streams
  /// from different sources stay distinct in the quality map.
  String? get source {
    final match = RegExp(
      r'(\S+)\s+\d{3,4}\s*p\b',
      caseSensitive: false,
    ).firstMatch(name);
    return match?.group(1);
  }

  /// Language label parsed from the title, e.g. "Hindi, English".
  ///
  /// Titles are `·`-separated segments such as "1080p · Hindi, English ·
  /// 15.1 GB", but the first segment is often a release name ("Fight Club
  /// 1999 2160p HDR10") and other segments are codecs or audio channels
  /// ("x264", "5.1") — those are skipped, not shown. Null when no segment
  /// reads as a language (the language only survives inside a release
  /// name, or the title carries none at all).
  String? get language {
    final candidates = _detailParts().where(
      (part) =>
          !_isQualityToken(part) &&
          !_isSizeToken(part) &&
          !_isJunkPart(part),
    );
    if (candidates.isEmpty) return null;
    return candidates.join(', ');
  }

  /// File size parsed from the title, e.g. "16.8 GB". Null when the title
  /// carries no size.
  String? get size {
    for (final part in _detailParts()) {
      if (_isSizeToken(part)) return part;
    }
    return null;
  }

  /// The title's `·`-separated segments, trimmed, empties dropped.
  List<String> _detailParts() => displayTitle
      .split('·')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();

  static bool _isQualityToken(String part) => RegExp(
        r'^(\d{3,4}p|4k|8k|uhd|hd|sd)$',
        caseSensitive: false,
      ).hasMatch(part);

  static bool _isSizeToken(String part) => RegExp(
        r'^\d+(\.\d+)?\s*(gb|mb|kb|tb)$',
        caseSensitive: false,
      ).hasMatch(part);

  /// A segment that is a release name, codec, or audio-channel label
  /// rather than a language: it carries a year, an embedded quality, a
  /// codec or format word, an audio-channel figure, a file extension, or
  /// is just far too long to be a language label.
  static bool _isJunkPart(String part) {
    if (part.length > 40) return true;
    return RegExp(
      r'\b(19|20)\d{2}\b|\b\d{3,4}p\b|\b(x264|x265|h264|h265|hevc|avc|bluray|web-?dl|webrip|hdr10?|dolby|dts|esub)\b|\b\d\.\d\b|\.(mkv|mp4|avi|mov)\b',
      caseSensitive: false,
    ).hasMatch(part);
  }

  /// Single-line display name: addon names are single-line in practice,
  /// but never let a stray newline break the row layout.
  String get displayName => _singleLine(name);

  /// Single-line display detail.
  String get displayTitle => _singleLine(title);

  static String _singleLine(String value) =>
      value.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Fetches live streams from the PlavioHD Stremio addon over plain HTTP.
abstract final class PlavioHd {
  static const String addonUrl = 'https://hd.plavio.site';

  /// Streams for a title, addressed by its TMDB id the way the addon's
  /// `tmdb:` id prefix expects: `tmdb:{id}` for movies,
  /// `tmdb:{id}:{season}:{episode}` for series episodes.
  ///
  /// Note the `tmdb:` form is not equally complete for every series: it
  /// returns streams for most shows, but some (e.g. Breaking Bad) come
  /// back empty while the addon's `tt...` (IMDb) form returns many. The
  /// player has no IMDb id for TV, so series use `tmdb:` here; threading
  /// the IMDb id through is a follow-up if a series shows no streams.
  static Future<List<PlavioStream>> fetchStreams({
    required int tmdbId,
    required bool isMovie,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    final type = isMovie ? 'movie' : 'series';
    final id = isMovie
        ? 'tmdb:$tmdbId'
        : 'tmdb:$tmdbId:$seasonNumber:$episodeNumber';
    final uri = Uri.parse('$addonUrl/stream/$type/$id.json');
    final response = await http
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PlavioHdException(
        'PlavioHD answered HTTP ${response.statusCode}',
      );
    }
    final body = jsonDecode(response.body);
    if (body is! Map<String, dynamic>) return const [];
    final rawStreams = body['streams'];
    if (rawStreams is! List) return const [];
    final streams = <PlavioStream>[];
    for (final raw in rawStreams) {
      if (raw is! Map<String, dynamic>) continue;
      final url = raw['url'];
      if (url is! String || url.isEmpty) continue;
      final name = raw['name'];
      final title = raw['title'];
      streams.add(
        PlavioStream(
          url: _directFileUrl(url),
          name: name is String && name.isNotEmpty ? name : url,
          title: title is String ? title : '',
          headers: _requestHeaders(raw['behaviorHints']),
        ),
      );
    }
    return streams;
  }

  /// Unwraps the addon's `/extract/` proxy URL to the direct file URL it
  /// redirects to (the `url=` query parameter, percent-decoded).
  ///
  /// The proxy answers a seek with a 302 to the file, and the player's
  /// HTTP stack does not deliver the seek's `Range` request intact across
  /// that redirect — so a progressive file served through the proxy can
  /// play but never seek, even though the file itself is seekable (its
  /// origin answers HTTP 206 to `Range`, and it carries a duration and a
  /// Cues index). A native player does not need the addon's CORS proxy, so
  /// the stream is stored unwrapped; the per-stream headers are still
  /// sent as-is. Any URL that is not an `/extract/` proxy URL, or whose
  /// `url=` value is not a usable http(s) URL, is returned unchanged.
  static String _directFileUrl(String url) {
    try {
      final uri = Uri.parse(url);
      if (!uri.path.contains('/extract/')) return url;
      final direct = uri.queryParameters['url'];
      if (direct == null || direct.isEmpty) return url;
      final directUri = Uri.tryParse(direct);
      if (directUri == null ||
          !(directUri.isScheme('http') || directUri.isScheme('https'))) {
        return url;
      }
      return direct;
    } catch (_) {
      return url;
    }
  }

  /// `behaviorHints.proxyHeaders.request` — the headers Stremio sends when
  /// requesting the stream URL.
  static Map<String, String>? _requestHeaders(Object? behaviorHints) {
    if (behaviorHints is! Map<String, dynamic>) return null;
    final proxyHeaders = behaviorHints['proxyHeaders'];
    if (proxyHeaders is! Map<String, dynamic>) return null;
    final request = proxyHeaders['request'];
    if (request is! Map) return null;
    final headers = <String, String>{
      for (final entry in request.entries)
        if (entry.value is String)
          entry.key.toString(): entry.value as String,
    };
    return headers.isEmpty ? null : headers;
  }
}

class PlavioHdException implements Exception {
  const PlavioHdException(this.message);

  final String message;

  @override
  String toString() => 'PlavioHdException: $message';
}
