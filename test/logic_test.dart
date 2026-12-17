import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moksh_player/models.dart';
import 'package:moksh_player/services/lyrics.dart';
import 'package:moksh_player/services/player.dart' show shuffledOrder;
import 'package:moksh_player/services/scanner.dart';
import 'package:moksh_player/services/stats.dart';
import 'package:moksh_player/services/store.dart';
import 'package:moksh_player/ui/settings.dart' show treeUriToPath;

Track t(String title, String artist) => Track(id: '/m/$title.mp3', title: title, artist: artist, uri: '/m/$title.mp3');

void main() {
  test('normalize strips feat and punctuation', () {
    expect(normalize('Kesariya (feat. Someone)'), 'kesariya');
    expect(normalize('Blinding Lights!'), 'blinding lights');
    expect(normalize('Song ft. X'), 'song');
  });

  test('track json round trip', () {
    final a = Track(id: 'au:1', title: 'A', artist: 'B', uri: 'https://x', remote: true, durationMs: 1000);
    final b = Track.fromJson(a.toJson());
    expect(b.id, a.id);
    expect(b.remote, true);
    expect(b.durationMs, 1000);
  });

  test('playlist import matches both orders and CSV', () {
    final s = Store.i;
    s.library = [t('Kesariya', 'Arijit Singh'), t('Blinding Lights', 'The Weeknd'), t('Believer', 'Imagine Dragons')];
    var (m, miss) = s.matchLines('Kesariya - Arijit Singh\nThe Weeknd - Blinding Lights\nUnknown Song - Nobody');
    expect(m.map((e) => e.title), ['Kesariya', 'Blinding Lights']);
    expect(miss, ['Unknown Song - Nobody']);
    (m, miss) = s.matchLines('"Track URI","Track Name","Artist Name(s)"\n"spotify:1","Believer","Imagine Dragons"\n"spotify:2","Kesariya (From ""Brahmastra"")","Arijit Singh"');
    expect(m.map((e) => e.title), ['Believer', 'Kesariya']);
    expect(miss, isEmpty);
  });

  test('wrong artist does not match', () {
    final s = Store.i;
    s.library = [t('Believer', 'Imagine Dragons')];
    final (m, miss) = s.matchLines('Believer - Some Other Band');
    expect(m, isEmpty);
    expect(miss.length, 1);
  });

  test('folder picker URI to path', () {
    expect(treeUriToPath(Uri.parse('content://com.android.externalstorage.documents/tree/primary%3AMusic%2FHindi')),
        '/storage/emulated/0/Music/Hindi');
    expect(treeUriToPath(Uri.parse('content://com.android.externalstorage.documents/tree/1A2B-3C4D%3ASongs')), '/storage/1A2B-3C4D/Songs');
    expect(treeUriToPath(Uri.parse('content://other/xyz')), isNull);
  });

  test('scanner finds audio, skips tiny files, .nomedia and hidden', () async {
    final dir = await Directory.systemTemp.createTemp('scan');
    final big = List<int>.filled(70 * 1024, 0);
    await File('${dir.path}/Arijit Singh - Kesariya.mp3').writeAsBytes(big);
    await File('${dir.path}/voice.mp3').writeAsBytes(List<int>.filled(1000, 0));
    await File('${dir.path}/notes.txt').writeAsBytes(big);
    await Directory('${dir.path}/hidden').create();
    await File('${dir.path}/hidden/.nomedia').writeAsString('');
    await File('${dir.path}/hidden/x.mp3').writeAsBytes(big);
    final res = await scanInBackground(ScanRequest([dir.path, '/does/not/exist'], '${dir.path}/art', {}));
    expect(res.length, 1);
    final tr = Track.fromJson(res.first);
    expect(tr.title, 'Kesariya');
    expect(tr.artist, 'Arijit Singh');
    // Second scan reuses the cache entry (same addedAt).
    final res2 = await scanInBackground(ScanRequest([dir.path], '${dir.path}/art', {tr.id: res.first}));
    expect(Track.fromJson(res2.first).addedAt, tr.addedAt);
    await dir.delete(recursive: true);
  });

  test('songs vs clips', () {
    expect(Store.isClip(clip('/storage/emulated/0/Music/song.mp3', ms: 200000)), false);
    expect(Store.isClip(clip('/storage/emulated/0/Music/sfx.mp3', ms: 8000)), true);
    expect(Store.isClip(clip('/storage/emulated/0/WhatsApp/Media/WhatsApp Audio/AUD-1.opus', ms: 200000)), true);
    expect(Store.isClip(clip('/storage/emulated/0/Download/Instagram/audio.m4a', ms: 200000)), true);
    expect(Store.isClip(clip('/storage/emulated/0/Recordings/Voice 001.m4a', ms: 300000)), true);
    expect(Store.isClip(clip('/storage/emulated/0/Music/unknown.mp3', size: 400 * 1024)), true);
    expect(Store.isClip(clip('/storage/emulated/0/Music/unknown.mp3', size: 5 * 1024 * 1024)), false);
    expect(Store.isClip(clip('/storage/emulated/0/Music/a.mp3', ms: 50000), minSongSeconds: 45), false);
  });

  test('album falls back to folder name, not generic folders', () {
    expect(clip('/storage/emulated/0/Music/Aashiqui 2/01.mp3').albumKey, 'Aashiqui 2');
    expect(clip('/storage/emulated/0/Download/01.mp3').albumKey, 'Unknown album');
  });

  test('shuffle keeps the chosen song first and every song once', () {
    final list = [for (var k = 0; k < 50; k++) t('s$k', 'a')];
    final o = shuffledOrder(list, list[17]);
    expect(o.first, list[17]);
    expect(o.length, 50);
    expect(o.toSet().length, 50);
    expect(o, isNot(equals(list)));
  });

  test('lyrics parsing synced and plain', () {
    final s = parseLyrics('[ar:X]\n[00:09.44] Line one\n[00:13.4]\n[01:02.123][02:00.00] Chorus');
    expect(s.length, 4);
    expect(s.first.at, const Duration(seconds: 9, milliseconds: 440));
    expect(s[1].at, const Duration(seconds: 13, milliseconds: 400));
    expect(s.last.text, 'Chorus');
    expect(s.last.at, const Duration(minutes: 2));
    final p = parseLyrics('\nHello\nWorld\n\n');
    expect(p.map((e) => e.text).toList(), ['Hello', 'World']);
    expect(p.first.at, isNull);
  });

  test('wrapped totals and ranking', () {
    final base = DateTime(2026, 12, 17, 20).millisecondsSinceEpoch;
    String e(int at, int ms, String title, String artist) => '{"at":$at,"ms":$ms,"t":"$title","a":"$artist","al":"Alb"}';
    final lines = [
      e(base, 200000, 'Kesariya', 'Arijit Singh'),
      e(base + 1000, 180000, 'Kesariya', 'Arijit Singh'),
      e(base + 2000, 10000, 'Believer', 'Imagine Dragons'),
      'garbage line',
      e(base - 100000000000, 999999, 'Old', 'Old'),
    ];
    final w = computeWrapped(lines, base - 1000, base + 100000);
    expect(w.totalMs, 390000);
    expect(w.plays, 2);
    expect(w.songs, 2);
    expect(w.topSongs.first.title, 'Kesariya');
    expect(w.topSongs.first.count, 2);
    expect(w.topArtists.first.title, 'Arijit Singh');
    expect(w.byHour[20], 390000);
    expect(w.minutes, 6);
  });
}

Track clip(String path, {int ms = 0, int size = 0}) => Track(id: path, title: 'x', artist: 'y', uri: path, durationMs: ms, size: size);
