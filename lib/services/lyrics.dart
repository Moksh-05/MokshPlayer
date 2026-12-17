import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models.dart';

class LyricLine {
  final Duration? at; // null for unsynced lyrics
  final String text;
  const LyricLine(this.at, this.text);
}

class Lyrics {
  final List<LyricLine> lines;
  final String source;
  const Lyrics(this.lines, this.source);
  bool get synced => lines.isNotEmpty && lines.first.at != null;
}

/// Parses "[mm:ss.xx] text" LRC lyrics. Falls back to plain lines.
List<LyricLine> parseLyrics(String raw) {
  final tag = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
  final out = <LyricLine>[];
  var anySync = false;
  for (final line in const LineSplitter().convert(raw)) {
    final matches = tag.allMatches(line).toList();
    if (matches.isEmpty) {
      if (!RegExp(r'^\[[a-z]+:.*\]$', caseSensitive: false).hasMatch(line.trim())) out.add(LyricLine(null, line.trim()));
      continue;
    }
    anySync = true;
    final text = line.substring(matches.last.end).trim();
    for (final m in matches) {
      final frac = m.group(3) ?? '0';
      final ms = int.parse(frac.padRight(3, '0').substring(0, 3));
      out.add(LyricLine(Duration(minutes: int.parse(m.group(1)!), seconds: int.parse(m.group(2)!), milliseconds: ms), text));
    }
  }
  if (anySync) {
    final synced = out.where((l) => l.at != null).toList()..sort((a, b) => a.at!.compareTo(b.at!));
    return synced;
  }
  // Trim leading/trailing blank lines of plain lyrics.
  while (out.isNotEmpty && out.first.text.isEmpty) {
    out.removeAt(0);
  }
  while (out.isNotEmpty && out.last.text.isEmpty) {
    out.removeLast();
  }
  return out;
}

/// Finds lyrics: saved copy, the song's own tags, a .lrc file next to it,
/// then LRCLIB (free lyrics database, synced when available).
class LyricsService {
  static final _mem = <String, Lyrics?>{};

  static Future<File> _cacheFile(Track t) async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/lyrics');
    await dir.create(recursive: true);
    return File('${dir.path}/${normalize('${t.artist} ${t.title}').hashCode.toUnsigned(32)}.json');
  }

  static Future<Lyrics?> get(Track t) async {
    if (_mem.containsKey(t.id)) return _mem[t.id];
    final cache = await _cacheFile(t);
    try {
      if (await cache.exists()) {
        final j = jsonDecode(await cache.readAsString()) as Map;
        final txt = j['text'] as String?;
        final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()));
        if (txt != null) return _mem[t.id] = Lyrics(parseLyrics(txt), j['src'] as String);
        if (age < const Duration(days: 3)) return null; // recently not found, don't hammer the server
      }
    } catch (_) {}

    String? text;
    var src = '';
    if (!t.remote) {
      final path = t.uri;
      text = await Isolate.run(() {
        try {
          final l = readMetadata(File(path)).lyrics;
          if (l != null && l.trim().isNotEmpty) return l;
        } catch (_) {}
        final lrc = File(path.replaceFirst(RegExp(r'\.[^.]+$'), '.lrc'));
        if (lrc.existsSync()) return lrc.readAsStringSync();
        return null;
      });
      if (text != null) src = 'From the song file';
    }
    if (text == null) {
      text = await _lrclib(t);
      if (text != null) src = 'Lyrics from LRCLIB';
    }
    try {
      await cache.writeAsString(jsonEncode({'text': text, 'src': src, 'at': DateTime.now().millisecondsSinceEpoch}));
    } catch (_) {}
    final res = text == null ? null : Lyrics(parseLyrics(text), src);
    if (text != null) _mem[t.id] = res;
    return res;
  }

  static Future<String?> _lrclib(Track t) async {
    const headers = {'User-Agent': 'MokshPlayer/1.0 (https://github.com/Moksh-05/MokshPlayer)'};
    final title = t.title.replaceAll(RegExp(r'\s*[\(\[](official|lyric|audio|video|hd|4k)[^\)\]]*[\)\]]', caseSensitive: false), '').trim();
    final artist = t.artist == 'Unknown artist' ? '' : t.artist.split(RegExp(r',|&| feat\.? | ft\.? ')).first.trim();
    String? pick(Map j) {
      final s = j['syncedLyrics'] as String?;
      if (s != null && s.trim().isNotEmpty) return s;
      final p = j['plainLyrics'] as String?;
      return (p != null && p.trim().isNotEmpty) ? p : null;
    }

    try {
      if (artist.isNotEmpty) {
        final q = {
          'track_name': title,
          'artist_name': artist,
          if (t.durationMs > 0) 'duration': (t.durationMs / 1000).round().toString(),
        };
        final r = await http.get(Uri.https('lrclib.net', '/api/get', q), headers: headers).timeout(const Duration(seconds: 10));
        if (r.statusCode == 200) {
          final v = pick(jsonDecode(utf8.decode(r.bodyBytes)) as Map);
          if (v != null) return v;
        }
      }
      final r = await http
          .get(Uri.https('lrclib.net', '/api/search', {'q': '$title $artist'.trim()}), headers: headers)
          .timeout(const Duration(seconds: 10));
      if (r.statusCode == 200) {
        final list = (jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map>();
        // Prefer a result whose length matches the song.
        list.sort((a, b) {
          final da = ((a['duration'] as num?) ?? 0) * 1000 - t.durationMs;
          final db = ((b['duration'] as num?) ?? 0) * 1000 - t.durationMs;
          return da.abs().compareTo(db.abs());
        });
        for (final j in list.take(5)) {
          if (t.durationMs > 0 && (((j['duration'] as num?) ?? 0) * 1000 - t.durationMs).abs() > 15000) continue;
          final v = pick(j);
          if (v != null) return v;
        }
      }
    } catch (_) {}
    return null;
  }
}
