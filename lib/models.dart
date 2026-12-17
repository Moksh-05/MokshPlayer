/// A song, either a local file or an online stream.
class Track {
  final String id; // local: file path. online: 'au:<id>' or 'dz:<id>'
  final String title;
  final String artist;
  final String album;
  final String uri; // local file path or https stream URL
  final bool remote;
  final bool previewOnly; // Deezer 30 second preview
  final String? art; // local file path (cover cache) or https URL
  final int durationMs;
  final int mtime; // local file modified time, used for scan cache
  final int size;
  final int addedAt;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.album = '',
    required this.uri,
    this.remote = false,
    this.previewOnly = false,
    this.art,
    this.durationMs = 0,
    this.mtime = 0,
    this.size = 0,
    this.addedAt = 0,
  });

  /// Album from tags, else the folder the song sits in (a ZIP imported as an
  /// album lands in its own folder), else "Unknown album".
  String get albumKey {
    if (album.isNotEmpty) return album;
    return folderName ?? 'Unknown album';
  }

  String? get folderName {
    if (remote) return null;
    final parts = uri.split('/');
    if (parts.length < 2) return null;
    final parent = parts[parts.length - 2];
    const generic = {'music', 'download', 'downloads', 'documents', '0', 'files', 'audio', 'songs', 'mp3', 'media'};
    return generic.contains(parent.toLowerCase()) ? null : parent;
  }

  Track copyWith({String? title, String? artist, String? album}) => Track(
        id: id,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        uri: uri,
        remote: remote,
        previewOnly: previewOnly,
        art: art,
        durationMs: durationMs,
        mtime: mtime,
        size: size,
        addedAt: addedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        't': title,
        'a': artist,
        'al': album,
        'u': uri,
        'r': remote,
        'p': previewOnly,
        'art': art,
        'd': durationMs,
        'm': mtime,
        's': size,
        'ad': addedAt,
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: j['id'] as String,
        title: (j['t'] as String?) ?? '',
        artist: (j['a'] as String?) ?? '',
        album: (j['al'] as String?) ?? '',
        uri: j['u'] as String,
        remote: (j['r'] as bool?) ?? false,
        previewOnly: (j['p'] as bool?) ?? false,
        art: j['art'] as String?,
        durationMs: (j['d'] as num?)?.toInt() ?? 0,
        mtime: (j['m'] as num?)?.toInt() ?? 0,
        size: (j['s'] as num?)?.toInt() ?? 0,
        addedAt: (j['ad'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) => other is Track && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

class Playlist {
  final String id;
  String name;
  final List<String> trackIds;
  final int createdAt;
  Playlist({required this.id, required this.name, List<String>? trackIds, int? createdAt})
      : trackIds = trackIds ?? [],
        createdAt = createdAt ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'tracks': trackIds, 'c': createdAt};
  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        name: j['name'] as String,
        trackIds: List<String>.from((j['tracks'] as List?) ?? const []),
        createdAt: (j['c'] as num?)?.toInt(),
      );
}

String fmtDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

/// Lowercase, strip accents/punctuation and "feat." parts, for matching.
String normalize(String s) {
  var x = s.toLowerCase();
  x = x.replaceAll(RegExp(r'\((feat|ft|with)[^)]*\)'), ' ');
  x = x.replaceAll(RegExp(r'\[(feat|ft|with)[^\]]*\]'), ' ');
  x = x.replaceAll(RegExp(r'\s(feat|ft)\.?\s.*$'), ' ');
  x = x.replaceAll(RegExp(r'[^a-z0-9\u0900-\u097f ]'), ' ');
  return x.replaceAll(RegExp(r'\s+'), ' ').trim();
}
