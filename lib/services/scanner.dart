import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import '../models.dart';

const audioExtensions = {'.mp3', '.m4a', '.flac', '.ogg', '.opus', '.wav', '.aac', '.wma', '.amr'};
const _minBytes = 60 * 1024; // skip voice notes and ringtones

bool isAudioPath(String p) {
  final l = p.toLowerCase();
  return audioExtensions.any(l.endsWith);
}

class ScanRequest {
  final List<String> roots;
  final String artDir;
  final Map<String, Map<String, dynamic>> cache; // path -> track json
  ScanRequest(this.roots, this.artDir, this.cache);
}

/// Runs in a background isolate so the UI never freezes.
Future<List<Map<String, dynamic>>> scanInBackground(ScanRequest req) =>
    Isolate.run(() => _scan(req));

List<Map<String, dynamic>> _scan(ScanRequest req) {
  final seen = <String>{};
  final out = <Map<String, dynamic>>[];
  Directory(req.artDir).createSync(recursive: true);
  for (final root in req.roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final f in _walk(dir)) {
      final path = f.path;
      if (!seen.add(path)) continue;
      FileStat st;
      try {
        st = f.statSync();
      } catch (_) {
        continue;
      }
      if (st.size < _minBytes) continue;
      final mtime = st.modified.millisecondsSinceEpoch;
      final cached = req.cache[path];
      if (cached != null && cached['m'] == mtime && cached['s'] == st.size) {
        out.add(cached);
        continue;
      }
      out.add(_readTrack(f, st, req.artDir, (cached?['ad'] as num?)?.toInt()).toJson());
    }
  }
  return out;
}

Iterable<File> _walk(Directory dir) sync* {
  List<FileSystemEntity> entries;
  try {
    entries = dir.listSync(followLinks: false);
  } catch (_) {
    return; // folder we may not read
  }
  if (entries.any((e) => e.path.endsWith('/.nomedia'))) return;
  for (final e in entries) {
    final name = e.path.split('/').last;
    if (name.startsWith('.')) continue;
    if (e is Directory) {
      if (name == 'Android') continue; // app private data, not music
      yield* _walk(e);
    } else if (e is File && isAudioPath(e.path)) {
      yield e;
    }
  }
}

Track _readTrack(File f, FileStat st, String artDir, int? addedAt) {
  final fileName = f.path.split('/').last;
  var title = fileName.replaceFirst(RegExp(r'\.[^.]+$'), '');
  var artist = '';
  var album = '';
  String? art;
  var dur = 0;
  // "Artist - Title.mp3" style names, used only when tags are missing.
  final dash = title.indexOf(' - ');
  final guessArtist = dash > 0 ? title.substring(0, dash).trim() : '';
  final guessTitle = dash > 0 ? title.substring(dash + 3).trim() : title;
  try {
    final md = readMetadata(f, getImage: true);
    if ((md.title ?? '').trim().isNotEmpty) title = md.title!.trim();
    if ((md.artist ?? '').trim().isNotEmpty) {
      artist = md.artist!.trim();
    } else if ((md.albumArtist ?? '').trim().isNotEmpty) {
      artist = md.albumArtist!.trim();
    }
    album = (md.album ?? '').trim();
    dur = md.duration?.inMilliseconds ?? 0;
    if (md.pictures.isNotEmpty) {
      final pic = md.pictures.firstWhere(
          (p) => p.pictureType == PictureType.coverFront,
          orElse: () => md.pictures.first);
      final ext = pic.mimetype.contains('png') ? 'png' : 'jpg';
      final key = '${f.path.hashCode.toUnsigned(32)}_${st.size}';
      final artFile = File('$artDir/$key.$ext');
      if (!artFile.existsSync()) artFile.writeAsBytesSync(pic.bytes, flush: false);
      art = artFile.path;
    }
  } catch (_) {
    // Corrupt or unsupported tags: fall back to the file name.
  }
  if (artist.isEmpty) {
    artist = guessArtist.isNotEmpty ? guessArtist : 'Unknown artist';
    if (guessArtist.isNotEmpty && title == fileName.replaceFirst(RegExp(r'\.[^.]+$'), '')) {
      title = guessTitle;
    }
  }
  return Track(
    id: f.path,
    title: title,
    artist: artist,
    album: album,
    uri: f.path,
    art: art,
    durationMs: dur,
    mtime: st.modified.millisecondsSinceEpoch,
    size: st.size,
    addedAt: addedAt ?? DateTime.now().millisecondsSinceEpoch,
  );
}
