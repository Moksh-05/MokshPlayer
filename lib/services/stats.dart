import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

import '../models.dart';

/// Listening history for Wrapped, kept on the phone (about 1 MB a year).
/// One line per listen in plays.jsonl.
class Stats {
  Stats._();
  static final Stats i = Stats._();

  late File _file;

  Future<void> init() async {
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/plays.jsonl');
  }

  /// Records one listen. Under 5 seconds counts as a skip and is ignored.
  void record(Track t, DateTime startedAt, int ms) {
    if (ms < 5000) return;
    final line = jsonEncode({
      'at': startedAt.millisecondsSinceEpoch,
      'ms': ms,
      't': t.title,
      'a': t.artist,
      'al': t.album,
    });
    try {
      _file.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  Future<int> sizeBytes() async {
    try {
      return await _file.exists() ? await _file.length() : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() async {
    try {
      if (await _file.exists()) await _file.delete();
    } catch (_) {}
  }

  Future<WrappedData> fetch(DateTime from, DateTime to) async {
    final path = _file.path;
    final a = from.millisecondsSinceEpoch, b = to.millisecondsSinceEpoch;
    return Isolate.run(() {
      final f = File(path);
      final lines = f.existsSync() ? f.readAsLinesSync() : const <String>[];
      return computeWrapped(lines, a, b);
    });
  }
}

/// Pure function so it can be unit tested.
WrappedData computeWrapped(List<String> lines, int fromMs, int toMs) {
  var total = 0, plays = 0;
  final song = <String, List<int>>{}; // key -> [ms, plays]
  final songInfo = <String, (String, String)>{};
  final artist = <String, int>{};
  final artistSongs = <String, Set<String>>{};
  final album = <String, int>{};
  final albumArtist = <String, String>{};
  final hours = <int, int>{};
  final days = <String>{};
  for (final l in lines) {
    if (l.trim().isEmpty) continue;
    Map j;
    try {
      j = jsonDecode(l) as Map;
    } catch (_) {
      continue;
    }
    final at = (j['at'] as num?)?.toInt() ?? 0;
    if (at < fromMs || at >= toMs) continue;
    final ms = (j['ms'] as num?)?.toInt() ?? 0;
    final t = (j['t'] as String?) ?? '', ar = (j['a'] as String?) ?? '', al = (j['al'] as String?) ?? '';
    final d = DateTime.fromMillisecondsSinceEpoch(at);
    total += ms;
    final counted = ms >= 30000;
    if (counted) plays++;
    final key = '$t\u0000$ar';
    final s = song.putIfAbsent(key, () => [0, 0]);
    s[0] += ms;
    if (counted) s[1]++;
    songInfo[key] = (t, ar);
    if (ar.isNotEmpty && ar != 'Unknown artist') {
      artist[ar] = (artist[ar] ?? 0) + ms;
      artistSongs.putIfAbsent(ar, () => {}).add(t);
    }
    if (al.isNotEmpty) {
      album[al] = (album[al] ?? 0) + ms;
      albumArtist[al] = ar;
    }
    hours[d.hour] = (hours[d.hour] ?? 0) + ms;
    days.add('${d.year}-${d.month}-${d.day}');
  }
  List<MapEntry<String, int>> top(Map<String, int> m, int n) => (m.entries.toList()..sort((x, y) => y.value - x.value)).take(n).toList();
  final topSongKeys = (song.entries.toList()..sort((x, y) => y.value[0] - x.value[0])).take(10);
  return WrappedData(
    totalMs: total,
    plays: plays,
    songs: song.length,
    artists: artist.length,
    days: days.length,
    topSongs: [for (final e in topSongKeys) WrappedItem(songInfo[e.key]!.$1, songInfo[e.key]!.$2, e.value[0], e.value[1])],
    topArtists: [for (final e in top(artist, 10)) WrappedItem(e.key, '', e.value, artistSongs[e.key]?.length ?? 0)],
    topAlbums: [for (final e in top(album, 5)) WrappedItem(e.key, albumArtist[e.key] ?? '', e.value, 0)],
    byHour: hours,
  );
}

class WrappedItem {
  final String title;
  final String subtitle;
  final int ms;
  final int count;
  WrappedItem(this.title, this.subtitle, this.ms, this.count);
}

class WrappedData {
  final int totalMs, plays, songs, artists, days;
  final List<WrappedItem> topSongs, topArtists, topAlbums;
  final Map<int, int> byHour;
  WrappedData({
    required this.totalMs,
    required this.plays,
    required this.songs,
    required this.artists,
    required this.days,
    required this.topSongs,
    required this.topArtists,
    required this.topAlbums,
    required this.byHour,
  });

  int get minutes => totalMs ~/ 60000;
}
