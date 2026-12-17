import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models.dart';
import 'online.dart';
import 'scanner.dart';

String newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

enum LibraryAccess { unknown, granted, denied, permanentlyDenied }

/// Single source of truth for library, likes, playlists and history.
/// Everything is saved to disk on the phone, so it all works offline.
class Store extends ChangeNotifier {
  Store._();
  static final Store i = Store._();

  late Directory _dir;
  /// Songs only (clips filtered out, your edits applied).
  List<Track> library = [];
  /// Short clips, voice notes, Instagram/WhatsApp audio, sound effects.
  List<Track> clips = [];
  List<Track> _raw = [];
  final Map<String, Track> _byId = {};
  final Map<String, Map<String, String>> overrides = {}; // id -> {t, a, al}
  final Set<String> forcedSongs = {};
  final Set<String> forcedClips = {};
  int minSongSeconds = 60;
  String listenerId = '';
  final Map<String, Track> savedOnline = {}; // liked or playlisted online songs
  final Set<String> liked = {};
  final List<Playlist> playlists = [];
  final List<String> recent = []; // newest first, track ids
  final List<String> recentSearches = [];
  final Map<String, int> playCounts = {};
  final List<String> extraFolders = [];
  String? importDir;

  bool scanning = false;
  DateTime? lastScan;
  LibraryAccess access = LibraryAccess.unknown;
  String? scanError;

  List<Track> suggestions = [];
  bool loadingSuggestions = false;
  bool online = false;
  DateTime? _lastSuggest;

  Timer? _saveTimer;

  Track? byId(String id) => _byId[id] ?? savedOnline[id];

  Future<void> init() async {
    _dir = await getApplicationSupportDirectory();
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        importDir = '${ext.path}/Music';
        await Directory(importDir!).create(recursive: true);
      }
    } catch (_) {}
    await _loadData();
    if (listenerId.isEmpty) {
      listenerId = newUuid();
      await saveNow();
    }
    await _loadLibraryCache();
    notifyListeners();
  }

  // ---------- persistence ----------
  File get _dataFile => File('${_dir.path}/data.json');
  File get _libFile => File('${_dir.path}/library.json');

  Future<void> _loadData() async {
    try {
      if (!await _dataFile.exists()) return;
      _applyData(jsonDecode(await _dataFile.readAsString()) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('data load failed: $e');
    }
  }

  void _applyData(Map<String, dynamic> j, {bool merge = false}) {
    if (!merge) {
      liked.clear();
      playlists.clear();
      recent.clear();
      playCounts.clear();
      extraFolders.clear();
      recentSearches.clear();
      overrides.clear();
      forcedSongs.clear();
      forcedClips.clear();
    }
    ((j['overrides'] as Map?) ?? const {}).forEach((k, v) {
      overrides[k as String] = Map<String, String>.from(v as Map);
    });
    forcedSongs.addAll(List<String>.from((j['forcedSongs'] as List?) ?? const []));
    forcedClips.addAll(List<String>.from((j['forcedClips'] as List?) ?? const []));
    minSongSeconds = ((j['minSong'] as num?) ?? minSongSeconds).toInt();
    final lid = j['listener'] as String?;
    if (lid != null && lid.length == 36) listenerId = lid;
    liked.addAll(List<String>.from((j['liked'] as List?) ?? const []));
    for (final p in ((j['playlists'] as List?) ?? const [])) {
      final pl = Playlist.fromJson(Map<String, dynamic>.from(p as Map));
      final existing = playlists.where((x) => x.id == pl.id).firstOrNull;
      if (existing == null) {
        playlists.add(pl);
      } else {
        for (final t in pl.trackIds) {
          if (!existing.trackIds.contains(t)) existing.trackIds.add(t);
        }
      }
    }
    for (final r in List<String>.from((j['recent'] as List?) ?? const [])) {
      if (!recent.contains(r)) recent.add(r);
    }
    ((j['counts'] as Map?) ?? const {}).forEach((k, v) {
      playCounts[k as String] = (playCounts[k] ?? 0) + (v as num).toInt();
    });
    for (final f in List<String>.from((j['folders'] as List?) ?? const [])) {
      if (!extraFolders.contains(f)) extraFolders.add(f);
    }
    for (final s in List<String>.from((j['searches'] as List?) ?? const [])) {
      if (!recentSearches.contains(s)) recentSearches.add(s);
    }
    for (final t in ((j['online'] as List?) ?? const [])) {
      final tr = Track.fromJson(Map<String, dynamic>.from(t as Map));
      savedOnline[tr.id] = tr;
    }
  }

  Map<String, dynamic> exportData() => {
        'app': 'MokshPlayer',
        'version': 1,
        'liked': liked.toList(),
        'playlists': playlists.map((p) => p.toJson()).toList(),
        'recent': recent.take(200).toList(),
        'counts': playCounts,
        'folders': extraFolders,
        'searches': recentSearches.take(15).toList(),
        'online': savedOnline.values.map((t) => t.toJson()).toList(),
        'overrides': overrides,
        'forcedSongs': forcedSongs.toList(),
        'forcedClips': forcedClips.toList(),
        'minSong': minSongSeconds,
        'listener': listenerId,
      };

  /// Restores a backup file. Merges so nothing already here is lost.
  Future<void> importData(String jsonText) async {
    final before = listenerId;
    final j = jsonDecode(jsonText);
    if (j is! Map || j['app'] != 'MokshPlayer') {
      throw const FormatException('This is not a Moksh Player backup file.');
    }
    _applyData(Map<String, dynamic>.from(j), merge: true);
    if (listenerId.isEmpty) listenerId = before;
    _rebuild();
    _changed();
    await rescan();
  }

  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), saveNow);
  }

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    await _atomicWrite(_dataFile, jsonEncode(exportData()));
  }

  Future<void> _atomicWrite(File f, String content) async {
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('save failed: $e');
    }
  }

  Future<void> _loadLibraryCache() async {
    try {
      if (!await _libFile.exists()) return;
      final list = jsonDecode(await _libFile.readAsString()) as List;
      _setLibrary(list.map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map))).toList());
    } catch (e) {
      debugPrint('library cache failed: $e');
    }
  }

  void _setLibrary(List<Track> tracks) {
    _raw = tracks;
    _rebuild();
  }

  /// Applies your edits and splits real songs from clips.
  void _rebuild() {
    final all = _raw.map((t) {
      final o = overrides[t.id];
      return o == null ? t : t.copyWith(title: o['t'], artist: o['a'], album: o['al']);
    }).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final songs = <Track>[], other = <Track>[];
    for (final t in all) {
      final clip = forcedSongs.contains(t.id)
          ? false
          : forcedClips.contains(t.id) || isClip(t, minSongSeconds: minSongSeconds);
      (clip ? other : songs).add(t);
    }
    library = songs;
    clips = other;
    _byId
      ..clear()
      ..addEntries(all.map((t) => MapEntry(t.id, t)));
  }

  static final _clipPath = RegExp(
      r'whatsapp|instagram|snapchat|telegram|tiktok|capcut|inshot|ringtone|notification|/alarms|recording|recorder|voice|call ?rec|sound ?effect|/sfx|/sounds?/|meme|status',
      caseSensitive: false);

  /// True for audio that is not a real song: short clips, app folders
  /// (WhatsApp, Instagram, recorders) and sound effects.
  static bool isClip(Track t, {int minSongSeconds = 60}) {
    if (t.remote) return false;
    if (_clipPath.hasMatch(t.uri)) return true;
    if (t.durationMs > 0) return t.durationMs < minSongSeconds * 1000;
    // Unknown length: small files are almost always clips (~1 min at 128 kbps).
    return t.size > 0 && t.size < 1000 * 1024;
  }

  void setMinSongSeconds(int v) {
    minSongSeconds = v;
    _rebuild();
    _changed();
  }

  void markAsSong(Track t, bool song) {
    if (song) {
      forcedClips.remove(t.id);
      forcedSongs.add(t.id);
    } else {
      forcedSongs.remove(t.id);
      forcedClips.add(t.id);
    }
    _rebuild();
    _changed();
  }

  void markManyAsClips(Iterable<Track> ts) {
    for (final t in ts) {
      forcedSongs.remove(t.id);
      forcedClips.add(t.id);
    }
    _rebuild();
    _changed();
  }

  /// Saves your edits in the app. The music file itself is not changed.
  void editTrack(Track t, {String? title, String? artist, String? album}) {
    final o = Map<String, String>.from(overrides[t.id] ?? const {});
    if (title != null) o['t'] = title.trim();
    if (artist != null) o['a'] = artist.trim();
    if (album != null) o['al'] = album.trim();
    overrides[t.id] = o;
    _rebuild();
    _changed();
  }

  void setAlbum(Iterable<Track> ts, String album) {
    for (final t in ts) {
      final o = Map<String, String>.from(overrides[t.id] ?? const {});
      o['al'] = album.trim();
      overrides[t.id] = o;
    }
    _rebuild();
    _changed();
  }

  // ---------- permissions + scanning ----------
  Future<bool> requestAccess() async {
    final results = await [Permission.audio, Permission.storage].request();
    final granted = results.values.any((s) => s.isGranted || s.isLimited);
    if (granted) {
      access = LibraryAccess.granted;
    } else if (results.values.any((s) => s.isPermanentlyDenied || s.isRestricted)) {
      access = LibraryAccess.permanentlyDenied;
    } else {
      access = LibraryAccess.denied;
    }
    unawaited(Permission.notification.request());
    notifyListeners();
    return granted;
  }

  Future<bool> _hasAccess() async =>
      (await Permission.audio.isGranted) || (await Permission.storage.isGranted);

  List<String> get scanRoots => [
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Downloads',
        '/storage/emulated/0/Documents',
        '/storage/emulated/0/Audiobooks',
        '/storage/emulated/0/Podcasts',
        ?importDir,
        ...extraFolders,
      ];

  Future<void> rescan({bool silent = false}) async {
    if (scanning) return;
    if (!await _hasAccess()) {
      if (!await requestAccess()) return;
    }
    access = LibraryAccess.granted;
    scanning = true;
    scanError = null;
    if (!silent) notifyListeners();
    try {
      final cache = {for (final t in library) t.id: t.toJson()};
      final res = await scanInBackground(ScanRequest(scanRoots, '${_dir.path}/art', cache));
      _setLibrary(res.map(Track.fromJson).toList());
      unawaited(_atomicWrite(_libFile, jsonEncode(library.map((t) => t.toJson()).toList())));
      lastScan = DateTime.now();
    } catch (e) {
      scanError = 'Could not read your music folders: $e';
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  /// Called when the app comes back to the foreground. Picks up new downloads.
  Future<void> syncIfStale() async {
    if (lastScan == null || DateTime.now().difference(lastScan!) > const Duration(seconds: 20)) {
      await rescan(silent: true);
    }
  }

  void addFolder(String path) {
    if (!extraFolders.contains(path)) extraFolders.add(path);
    _changed();
    rescan();
  }

  void removeFolder(String path) {
    extraFolders.remove(path);
    _changed();
    rescan();
  }

  // ---------- likes, playlists, history ----------
  bool isLiked(String id) => liked.contains(id);

  void toggleLike(Track t) {
    if (!liked.remove(t.id)) {
      liked.add(t.id);
      if (t.remote) savedOnline[t.id] = t;
    }
    _changed();
  }

  List<Track> get likedTracks => liked.map(byId).whereType<Track>().toList().reversed.toList();

  Playlist createPlaylist(String name) {
    final p = Playlist(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name.trim());
    playlists.insert(0, p);
    _changed();
    return p;
  }

  void renamePlaylist(Playlist p, String name) {
    p.name = name.trim();
    _changed();
  }

  void deletePlaylist(Playlist p) {
    playlists.remove(p);
    _changed();
  }

  /// Returns false if the song was already in the playlist.
  bool addToPlaylist(Playlist p, Track t) {
    if (p.trackIds.contains(t.id)) return false;
    p.trackIds.add(t.id);
    if (t.remote) savedOnline[t.id] = t;
    _changed();
    return true;
  }

  void removeFromPlaylist(Playlist p, int index) {
    if (index < 0 || index >= p.trackIds.length) return;
    p.trackIds.removeAt(index);
    _changed();
  }

  /// [newIndex] is the final position (already adjusted for the removal).
  void reorderPlaylist(Playlist p, int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= p.trackIds.length) return;
    newIndex = newIndex.clamp(0, p.trackIds.length - 1);
    final id = p.trackIds.removeAt(oldIndex);
    p.trackIds.insert(newIndex, id);
    _changed();
  }

  List<Track> playlistTracks(Playlist p) => p.trackIds.map(byId).whereType<Track>().toList();

  void recordPlay(Track t) {
    recent.remove(t.id);
    recent.insert(0, t.id);
    if (recent.length > 200) recent.removeRange(200, recent.length);
    playCounts[t.id] = (playCounts[t.id] ?? 0) + 1;
    if (t.remote) savedOnline.putIfAbsent(t.id, () => t);
    _changed();
  }

  List<Track> get recentTracks => recent.map(byId).whereType<Track>().take(30).toList();

  List<Track> get mostPlayed {
    final ids = playCounts.keys.toList()..sort((a, b) => playCounts[b]!.compareTo(playCounts[a]!));
    return ids.map(byId).whereType<Track>().take(20).toList();
  }

  List<Track> get recentlyAdded {
    final l = [...library]..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return l.take(20).toList();
  }

  void addRecentSearch(String q) {
    q = q.trim();
    if (q.isEmpty) return;
    recentSearches.remove(q);
    recentSearches.insert(0, q);
    if (recentSearches.length > 15) recentSearches.removeLast();
    _changed();
  }

  void clearRecentSearches() {
    recentSearches.clear();
    _changed();
  }

  // ---------- grouping ----------
  Map<String, List<Track>> get byArtist {
    final m = <String, List<Track>>{};
    for (final t in library) {
      m.putIfAbsent(t.artist, () => []).add(t);
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
  }

  Map<String, List<Track>> get byAlbum {
    final m = <String, List<Track>>{};
    for (final t in library) {
      m.putIfAbsent(t.albumKey, () => []).add(t);
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
  }

  List<Track> searchLibrary(String q) {
    final n = normalize(q);
    if (n.isEmpty) return [];
    final words = n.split(' ');
    final scored = <(Track, int)>[];
    for (final t in library) {
      final title = normalize(t.title), artist = normalize(t.artist), album = normalize(t.album);
      final hay = '$title $artist $album';
      if (!words.every(hay.contains)) continue;
      var score = 0;
      if (title.startsWith(n)) score += 3;
      if (artist.startsWith(n)) score += 2;
      if (title.contains(n)) score += 1;
      scored.add((t, score));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return scored.map((e) => e.$1).toList();
  }

  // ---------- suggestions ----------
  Future<void> refreshSuggestions({bool force = false}) async {
    if (loadingSuggestions) return;
    if (!force && _lastSuggest != null && DateTime.now().difference(_lastSuggest!) < const Duration(minutes: 10)) return;
    loadingSuggestions = true;
    notifyListeners();
    try {
      online = await Online.isOnline();
      if (!online) return;
      // Seed from what is actually played most, then the rest of the library.
      final seeds = <String>{
        ...mostPlayed.map((t) => t.artist),
        ...likedTracks.map((t) => t.artist),
        ...library.map((t) => t.artist),
      }.where((a) => a != 'Unknown artist').take(12).toList();
      final known = library.map((t) => normalize(t.artist)).toSet();
      if (seeds.isEmpty) {
        suggestions = await Online.audiusTrending();
      } else {
        suggestions = await Online.suggestFor(seeds, known);
        if (suggestions.isEmpty) suggestions = await Online.audiusTrending();
      }
      _lastSuggest = DateTime.now();
    } catch (_) {
      // keep the previous suggestions
    } finally {
      loadingSuggestions = false;
      notifyListeners();
    }
  }

  // ---------- playlist import (e.g. Spotify export) ----------
  /// Accepts pasted lines like "Song - Artist" or an Exportify CSV.
  /// Returns (matched, unmatched lines).
  (List<Track>, List<String>) matchLines(String text) {
    final lines = const LineSplitter().convert(text).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return ([], []);
    final pairs = <(String, String)>[];
    final header = _csvSplit(lines.first).map((h) => h.toLowerCase()).toList();
    final ti = header.indexWhere((h) => h == 'track name' || h == 'name' || h == 'title');
    final ai = header.indexWhere((h) => h.startsWith('artist'));
    if (ti >= 0) {
      for (final l in lines.skip(1)) {
        final c = _csvSplit(l);
        if (ti < c.length) pairs.add((c[ti], ai >= 0 && ai < c.length ? c[ai] : ''));
      }
    } else {
      for (final l in lines) {
        final parts = l.split(RegExp(r'\s+[-–—]\s+|\s+by\s+', caseSensitive: false));
        pairs.add((parts.first, parts.length > 1 ? parts[1] : ''));
      }
    }
    final matched = <Track>[];
    final missing = <String>[];
    for (final (title, artist) in pairs) {
      // People write both "Song - Artist" and "Artist - Song", so try both.
      final best = _findMatch(title, artist) ?? (artist.isEmpty ? null : _findMatch(artist, title));
      if (best != null) {
        if (!matched.contains(best)) matched.add(best);
      } else {
        missing.add(artist.isEmpty ? title : '$title - $artist');
      }
    }
    return (matched, missing);
  }

  Track? _findMatch(String title, String artist) {
    final nt = normalize(title), na = normalize(artist.split(',').first.split(';').first);
    if (nt.isEmpty) return null;
    Track? loose;
    for (final t in library) {
      final tt = normalize(t.title);
      final titleHit = tt == nt || (tt.length > 3 && nt.contains(tt)) || (nt.length > 3 && tt.contains(nt));
      if (!titleHit) continue;
      final ta = normalize(t.artist);
      if (na.isEmpty || ta.contains(na) || (ta.isNotEmpty && na.contains(ta))) {
        if (tt == nt) return t; // exact title + artist
        loose ??= t;
      } else if (na.isEmpty) {
        loose ??= t;
      }
    }
    return loose;
  }

  List<String> _csvSplit(String line) {
    final out = <String>[];
    final sb = StringBuffer();
    var q = false;
    for (var k = 0; k < line.length; k++) {
      final c = line[k];
      if (c == '"') {
        if (q && k + 1 < line.length && line[k + 1] == '"') {
          sb.write('"');
          k++;
        } else {
          q = !q;
        }
      } else if (c == ',' && !q) {
        out.add(sb.toString());
        sb.clear();
      } else {
        sb.write(c);
      }
    }
    out.add(sb.toString());
    return out.map((s) => s.trim()).toList();
  }
}
