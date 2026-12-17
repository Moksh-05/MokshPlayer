import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moksh_player/models.dart';
import 'package:moksh_player/services/scanner.dart';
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
}
