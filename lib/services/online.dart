import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';

/// Legal, keyless sources only.
/// Audius: full songs that artists uploaded for free streaming, no ads.
/// Deezer public API: related artists and 30 second previews.
class Online {
  static const _app = 'MokshPlayer';
  static const _timeout = Duration(seconds: 12);
  static final _client = http.Client();
  static const _audiusHost = 'https://api.audius.co';

  static Future<dynamic> _get(String url) async {
    final r = await _client.get(Uri.parse(url)).timeout(_timeout);
    if (r.statusCode != 200) throw http.ClientException('HTTP ${r.statusCode}', Uri.parse(url));
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  static Future<bool> isOnline() async {
    try {
      final r = await _client.head(Uri.parse('https://api.deezer.com/')).timeout(const Duration(seconds: 5));
      return r.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  /// Free to stream: not paywalled or gated.
  static bool _streamable(Map t) =>
      t['is_streamable'] != false && t['is_stream_gated'] != true && ((t['access'] as Map?)?['stream'] ?? true) == true;

  static Track _audiusTrack(Map t) {
    final id = t['id'].toString();
    final artwork = t['artwork'] as Map?;
    return Track(
      id: 'au:$id',
      title: (t['title'] as String?) ?? 'Untitled',
      artist: ((t['user'] as Map?)?['name'] as String?) ?? 'Unknown artist',
      album: (t['genre'] as String?) ?? '',
      uri: '$_audiusHost/v1/tracks/$id/stream?app_name=$_app',
      remote: true,
      art: artwork?['480x480'] as String? ?? artwork?['150x150'] as String?,
      durationMs: ((t['duration'] as num?) ?? 0).toInt() * 1000,
    );
  }

  static Future<List<Track>> searchAudius(String q, {int limit = 20}) async {
    if (q.trim().isEmpty) return [];
    final r = await _get('$_audiusHost/v1/tracks/search?query=${Uri.encodeQueryComponent(q)}&app_name=$_app');
    final list = ((r['data'] as List?) ?? const []).cast<Map>();
    return list.where(_streamable).take(limit).map(_audiusTrack).toList();
  }

  static Future<List<Track>> audiusTrending() async {
    final r = await _get('$_audiusHost/v1/tracks/trending?app_name=$_app');
    return ((r['data'] as List?) ?? const []).cast<Map>().where(_streamable).take(20).map(_audiusTrack).toList();
  }

  static Track _deezerTrack(Map t, String artist) => Track(
        id: 'dz:${t['id']}',
        title: (t['title'] as String?) ?? '',
        artist: artist,
        album: ((t['album'] as Map?)?['title'] as String?) ?? '',
        uri: t['preview'] as String,
        remote: true,
        previewOnly: true,
        art: (t['album'] as Map?)?['cover_medium'] as String?,
        durationMs: 30000,
      );

  static Future<List<Track>> searchDeezer(String q) async {
    if (q.trim().isEmpty) return [];
    final r = await _get('https://api.deezer.com/search?q=${Uri.encodeQueryComponent(q)}&limit=15');
    return ((r['data'] as List?) ?? const [])
        .cast<Map>()
        .where((t) => (t['preview'] as String?)?.isNotEmpty ?? false)
        .map((t) => _deezerTrack(t, ((t['artist'] as Map?)?['name'] as String?) ?? ''))
        .toList();
  }

  /// Suggestions built from the artists in the user's library.
  /// Returns (related artists' songs, artist names used as seeds).
  /// Which of your artists led to each suggestion (track id -> artist).
  static final Map<String, String> seedOf = {};

  static Future<List<Track>> suggestFor(List<String> seedArtists, Set<String> knownArtists) async {
    final seeds = [...seedArtists]..shuffle();
    final out = <Track>[];
    final futures = <Future<void>>[];
    for (final name in seeds.take(4)) {
      futures.add(() async {
        try {
          final s = await _get('https://api.deezer.com/search/artist?q=${Uri.encodeQueryComponent(name)}&limit=1');
          final found = (s['data'] as List?) ?? const [];
          if (found.isEmpty) return;
          final rel = await _get('https://api.deezer.com/artist/${found.first['id']}/related?limit=6');
          final related = ((rel['data'] as List?) ?? const []).cast<Map>()
              .where((a) => !knownArtists.contains(normalize(a['name'] as String)))
              .take(3);
          for (final a in related) {
            // Prefer the full free version on Audius when the artist is there.
            final full = await searchAudius(a['name'] as String, limit: 3).catchError((_) => <Track>[]);
            final match = full.where((t) => normalize(t.artist) == normalize(a['name'] as String)).toList();
            if (match.isNotEmpty) {
              for (final m in match.take(2)) {
                seedOf[m.id] = name;
                out.add(m);
              }
              continue;
            }
            final top = await _get('https://api.deezer.com/artist/${a['id']}/top?limit=2');
            for (final t in ((top['data'] as List?) ?? const []).cast<Map>()) {
              if ((t['preview'] as String?)?.isNotEmpty ?? false) {
                final tr = _deezerTrack(t, a['name'] as String);
                seedOf[tr.id] = name;
                out.add(tr);
              }
            }
          }
        } catch (_) {}
      }());
    }
    await Future.wait(futures);
    final unique = <String, Track>{for (final t in out) t.id: t};
    return unique.values.toList()..shuffle();
  }
}
