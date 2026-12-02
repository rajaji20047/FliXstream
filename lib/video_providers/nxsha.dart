import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:http/http.dart' as http;

import '../functions/video_utils.dart';
import 'common.dart';

/// One server ("scraper") offered by the NxSha addon
/// (https://nxsha.space). The site aggregates third-party scrapers and
/// plays their streams through its own API; it hosts no media itself.
class NxShaServer {
  const NxShaServer({
    required this.scraper,
    required this.name,
    this.quality,
    this.isDefault = false,
  });

  /// The scraper slug the sources endpoint selects on (`provider`
  /// field), e.g. "awsind", "nitro", "castle".
  final String scraper;

  /// Display name from the server list, e.g. "AwsPly-[Multi-Lang]".
  final String name;

  /// Advertised quality, e.g. "HD/SD/FHD". Null when the entry has none.
  final String? quality;

  /// The site's default server (AwsPly). Listed first.
  final bool isDefault;
}

/// One stream offered by a NxSha server: a direct `.m3u8` URL.
///
/// The URL is time-bound and IP-bound (it embeds an expiry timestamp and
/// the requester's IP), so it is fetched at play time and never cached —
/// a stored URL is dead within minutes and useless on another network.
class NxShaStream {
  const NxShaStream({
    required this.url,
    required this.label,
    this.headers,
    this.type = 'm3u8',
  });

  /// Direct stream URL (an `.m3u8`).
  final String url;

  /// Display label from the API, e.g. "hguider | 1080P".
  final String label;

  /// Per-stream request headers from the source entry. Empty on every
  /// source seen so far — kept for parity with PlavioStream.
  final Map<String, String>? headers;

  /// Vertical resolution parsed from the label, e.g. "1080p". Falls back
  /// to the same "unknown quality" label the provider links use.
  String get quality {
    final height = VideoUtils.videoQualityHeight(label);
    return height == null ? 'unknown quality' : '${height}p';
  }

  /// Whether this is an HLS stream. All sources seen so far are
  /// `type: "m3u8"`; the URL check covers the same for any new shape.
  bool get isM3U8 =>
      type == 'm3u8' || url.toLowerCase().contains('.m3u8');

  /// The API's `type` field (`"m3u8"` on every source seen so far).
  final String type;

  /// Single-line display label: API labels are single-line in practice,
  /// but never let a stray newline break the row layout.
  String get displayLabel => _singleLine(label);

  static String _singleLine(String value) =>
      value.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Fetches live servers and streams from the NxSha site over plain HTTP.
///
/// The site's API encrypts both directions with CryptoJS-compatible
/// AES-256-CBC, passphrase-based ("Salted__" OpenSSL format,
/// EVP_BytesToKey with MD5). The passphrase is the site's own client-side
/// constant, readable by anyone who loads the site — not a user secret.
/// The site can rotate it or change the scheme; if it does, the API stops
/// answering and this constant is what needs updating. No login, no
/// CAPTCHA on this path (the math CAPTCHA lives only on the `/dl/`
/// download page).
abstract final class NxSha {
  static const String baseUrl = 'https://nxsha.space';

  /// The site's client-side API passphrase, from its own shipped JS.
  static const String _apiPassphrase =
      '38c8cd65d781936f4b9fe1fd985234fd7335699855051abf76ea3493bcfc0120';

  /// Playable web servers for a title, in the site's order with its
  /// default first. Download-only scrapers (hdhub4u, moviesdrive,
  /// filmyfly, ...) return download links, not playable streams, so
  /// `web_support: false` entries are dropped, as are offline or
  /// disabled ones.
  static Future<List<NxShaServer>> fetchServers({
    required int tmdbId,
    String imdbId = '',
    required bool isMovie,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    final q = _encryptRequest({
      'tmdbId': tmdbId,
      'imdb_id': imdbId,
      'type': isMovie ? 'movie' : 'tv',
      'season': isMovie ? null : seasonNumber,
      'episode': isMovie ? null : episodeNumber,
    });
    final uri = Uri.parse(
      '$baseUrl/api/servers',
    ).replace(queryParameters: {'q': q});
    final response = await http
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NxShaException('NxSha answered HTTP ${response.statusCode}');
    }
    final body = _decryptResponse(response.body);
    final rawServers = body['servers'];
    if (rawServers is! List) return const [];
    final servers = <NxShaServer>[];
    for (final raw in rawServers) {
      if (raw is! Map<String, dynamic>) continue;
      final scraper = raw['scraper'];
      if (scraper is! String || scraper.isEmpty) continue;
      if (raw['web_support'] != true) continue;
      if (raw['status'] != 'online') continue;
      if (raw['isDisable'] == true) continue;
      final name = raw['name'];
      servers.add(
        NxShaServer(
          scraper: scraper,
          name: name is String && name.isNotEmpty ? name : scraper,
          quality: raw['quality'] is String
              ? raw['quality'] as String
              : null,
          isDefault: raw['default'] == true,
        ),
      );
    }
    // Default first, the site's order otherwise.
    return [
      ...servers.where((server) => server.isDefault),
      ...servers.where((server) => !server.isDefault),
    ];
  }

  /// Streams from one server, fetched at the moment its row is tapped.
  /// The `provider` field selects the server: it is the server's
  /// `scraper` slug, verified live (`provider: 'nitro'` returns nitro's
  /// sources; the other candidate fields — `server`, `serverId`, `id`,
  /// `scraper` — return none). The field is required: without it the
  /// API returns an empty list.
  static Future<List<NxShaStream>> fetchSources({
    required String provider,
    required int tmdbId,
    String imdbId = '',
    required bool isMovie,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    final q = _encryptRequest({
      'tmdbId': tmdbId,
      'imdb_id': imdbId,
      'type': isMovie ? 'movie' : 'tv',
      'season': isMovie ? null : seasonNumber,
      'episode': isMovie ? null : episodeNumber,
      'provider': provider,
    });
    final uri = Uri.parse('$baseUrl/api/sources');
    final response = await http
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'q': q}),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NxShaException('NxSha answered HTTP ${response.statusCode}');
    }
    final body = _decryptResponse(response.body);
    final rawSources = body['sources'];
    if (rawSources is! List) return const [];
    final streams = <NxShaStream>[];
    for (final raw in rawSources) {
      if (raw is! Map<String, dynamic>) continue;
      final url = raw['url'];
      if (url is! String || url.isEmpty) continue;
      // Embedded (iframe) players cannot play in the native player.
      if (raw['isEmbed'] == true) continue;
      final label = raw['label'] ?? raw['quality'];
      streams.add(
        NxShaStream(
          url: url,
          label: label is String && label.isNotEmpty ? label : url,
          headers: _requestHeaders(raw['headers']),
          type: raw['type'] is String ? raw['type'] as String : 'm3u8',
        ),
      );
    }
    return streams;
  }

  /// The `headers` object on a source entry, when the API supplies one.
  static Map<String, String>? _requestHeaders(Object? headers) {
    if (headers is! Map) return null;
    final out = <String, String>{
      for (final entry in headers.entries)
        if (entry.value is String)
          entry.key.toString(): entry.value as String,
    };
    return out.isEmpty ? null : out;
  }

  /// Encrypts a request payload the way the site's own client does:
  /// CryptoJS AES-256-CBC with a passphrase, "Salted__" OpenSSL format,
  /// then URL-safe base64.
  static String _encryptRequest(Map<String, Object?> payload) {
    final json = jsonEncode({
      ...payload,
      '_req_ts': DateTime.now().millisecondsSinceEpoch,
      '_req_salt': _randomSalt(),
    });
    final salt = _randomBytes(8);
    final derived = _evpBytesToKey(utf8.encode(_apiPassphrase), salt, 48);
    final key = encrypt.Key(Uint8List.fromList(derived.sublist(0, 32)));
    final iv = encrypt.IV(Uint8List.fromList(derived.sublist(32, 48)));
    final encrypter = encrypt.Encrypter(
      encrypt.AES(key, mode: encrypt.AESMode.cbc),
    );
    final encrypted = encrypter.encrypt(json, iv: iv);
    final out = BytesBuilder()
      ..add(ascii.encode('Salted__'))
      ..add(salt)
      ..add(encrypted.bytes);
    return base64Encode(out.toBytes())
        .replaceAll('+', '-')
        .replaceAll('/', '_')
        .replaceAll('=', '');
  }

  /// Decrypts an API response body (`{"_hash": ...}`) back to its JSON.
  static Map<String, dynamic> _decryptResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const NxShaException('NxSha answered with an unreadable body');
    }
    final hash = decoded['_hash'];
    if (hash is! String || hash.isEmpty) {
      throw const NxShaException('NxSha answered without a payload');
    }
    var base64 = hash.replaceAll('-', '+').replaceAll('_', '/');
    while (base64.length % 4 != 0) {
      base64 += '=';
    }
    final bytes = base64Decode(base64);
    if (bytes.length < 16 ||
        ascii.decode(bytes.sublist(0, 8)) != 'Salted__') {
      throw const NxShaException('NxSha answered with a bad payload');
    }
    final salt = bytes.sublist(8, 16);
    final derived = _evpBytesToKey(utf8.encode(_apiPassphrase), salt, 48);
    final key = encrypt.Key(Uint8List.fromList(derived.sublist(0, 32)));
    final iv = encrypt.IV(Uint8List.fromList(derived.sublist(32, 48)));
    final encrypter = encrypt.Encrypter(
      encrypt.AES(key, mode: encrypt.AESMode.cbc),
    );
    final plain = encrypter.decrypt(
      encrypt.Encrypted(Uint8List.fromList(bytes.sublist(16))),
      iv: iv,
    );
    final parsed = jsonDecode(plain);
    if (parsed is! Map<String, dynamic>) {
      throw const NxShaException('NxSha answered with an unreadable body');
    }
    return parsed;
  }

  /// OpenSSL EVP_BytesToKey with MD5, one iteration — the KDF CryptoJS
  /// uses for passphrase-based AES: D_i = MD5(D_{i-1} + password + salt).
  static List<int> _evpBytesToKey(
    List<int> password,
    List<int> salt,
    int length,
  ) {
    final out = <int>[];
    var prev = <int>[];
    while (out.length < length) {
      final digest = crypto.md5.convert([...prev, ...password, ...salt]);
      prev = digest.bytes;
      out.addAll(prev);
    }
    return out.sublist(0, length);
  }

  static String _randomSalt() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return List.generate(
      10,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }

  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List.generate(length, (_) => random.nextInt(256)),
    );
  }
}

class NxShaException implements Exception {
  const NxShaException(this.message);

  final String message;

  @override
  String toString() => 'NxShaException: $message';
}
