import 'dart:convert';
import 'dart:io';

import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models.dart';
import '../services/player.dart';
import '../services/scanner.dart';
import '../services/store.dart';
import '../services/updater.dart';
import 'collection.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wrapped.dart';

Future<void> openAppSettingsSafe() async {
  try {
    await openAppSettings();
  } catch (_) {
    toast('Open Settings > Apps > Moksh Player > Permissions');
  }
}

/// Copies picked audio files into the app's music folder, then refreshes.
Future<void> importSongs(BuildContext context) async {
  final dir = Store.i.importDir;
  if (dir == null) {
    toast('Import is not available on this phone. Use "Add a music folder" instead.');
    return;
  }
  List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(type: FileType.audio, dialogTitle: 'Pick songs to import');
  } catch (e) {
    toast('Could not open the file picker.');
    return;
  }
  if (files.isEmpty) return;
  var added = 0, skipped = 0;
  toast('Importing ${files.length} ${files.length == 1 ? 'song' : 'songs'}...');
  for (final f in files) {
    final name = f.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (!isAudioPath(name)) {
      skipped++;
      continue;
    }
    final dest = File('$dir/$name');
    if (await dest.exists()) {
      skipped++;
      continue;
    }
    try {
      final sink = dest.openWrite();
      await sink.addStream(f.readAsByteStream());
      await sink.close();
      added++;
    } catch (_) {
      skipped++;
      if (await dest.exists()) await dest.delete();
    }
  }
  await Store.i.rescan();
  toast(skipped == 0 ? 'Imported $added songs' : 'Imported $added, skipped $skipped (already there or not audio)');
}

/// Unzips a ZIP of songs into its own folder and makes it one album
/// named after the ZIP file.
Future<void> importZip(BuildContext context) async {
  final dir = Store.i.importDir;
  if (dir == null) {
    toast('Import is not available on this phone.');
    return;
  }
  List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['zip'], dialogTitle: 'Pick a ZIP of songs');
  } catch (_) {
    toast('Could not open the file picker.');
    return;
  }
  if (files.isEmpty || !context.mounted) return;
  final f = files.first;
  var album = f.name.replaceFirst(RegExp(r'\.zip$', caseSensitive: false), '').replaceAll('_', ' ').trim();
  album = album.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
  if (album.isEmpty) album = 'Imported album';
  var outDir = Directory('$dir/$album');
  var n = 2;
  while (outDir.existsSync()) {
    outDir = Directory('$dir/$album ($n)');
    n++;
  }
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog(
    context: context,
    useRootNavigator: true,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      backgroundColor: AppColors.surface,
      content: Row(children: [
        CircularProgressIndicator(),
        SizedBox(width: 20),
        Expanded(child: Text('Unzipping album...')),
      ]),
    ),
  );
  File? tmp;
  try {
    tmp = File('${(await getTemporaryDirectory()).path}/import_${DateTime.now().millisecondsSinceEpoch}.zip');
    final sink = tmp.openWrite();
    await sink.addStream(f.readAsByteStream());
    await sink.close();
    final zipPath = tmp.path, outPath = outDir.path;
    await outDir.create(recursive: true);
    final count = await Isolate.run(() async {
      await extractFileToDisk(zipPath, outPath);
      var songs = 0;
      for (final e in Directory(outPath).listSync(recursive: true)) {
        if (e is! File) continue;
        final name = e.path.split('/').last;
        if (name.startsWith('.') || e.path.contains('__MACOSX')) {
          e.deleteSync();
        } else if (isAudioPath(e.path)) {
          songs++;
        }
      }
      return songs;
    });
    if (count == 0) {
      await outDir.delete(recursive: true);
      nav.pop();
      toast('No songs found in that ZIP.');
      return;
    }
    await Store.i.rescan();
    final added = Store.i.library.followedBy(Store.i.clips).where((t) => t.uri.startsWith('${outDir.path}/')).toList();
    final name = outDir.path.split('/').last;
    Store.i.setAlbum(added, name);
    for (final t in added) {
      if (Store.i.clips.any((c) => c.id == t.id)) Store.i.markAsSong(t, true);
    }
    nav.pop();
    toast('Imported "$name" with $count songs');
  } catch (e) {
    nav.pop();
    toast('Could not unzip that file. Is it a normal ZIP?');
    try {
      if (outDir.existsSync()) await outDir.delete(recursive: true);
    } catch (_) {}
  } finally {
    try {
      await tmp?.delete();
    } catch (_) {}
  }
}

/// Converts an Android folder picker URI into a real path we can scan.
String? treeUriToPath(Uri uri) {
  if (uri.scheme == 'file') return uri.toFilePath();
  final seg = uri.pathSegments;
  final i = seg.indexOf('tree');
  if (i < 0 || i + 1 >= seg.length) return null;
  final docId = Uri.decodeComponent(seg[i + 1]); // e.g. primary:Music/Hindi
  final colon = docId.indexOf(':');
  if (colon < 0) return null;
  final volume = docId.substring(0, colon);
  final rel = docId.substring(colon + 1);
  final base = volume == 'primary' ? '/storage/emulated/0' : '/storage/$volume';
  return rel.isEmpty ? base : '$base/$rel';
}

Future<void> addMusicFolder(BuildContext context) async {
  try {
    final uri = await FilePicker.pickDirectory(dialogTitle: 'Pick a folder with music');
    if (uri == null) return;
    final path = treeUriToPath(uri);
    if (path == null || !Directory(path).existsSync()) {
      toast('That folder cannot be read. Pick one on your phone storage.');
      return;
    }
    Store.i.addFolder(path);
    toast('Added ${path.split('/').last}. Scanning...');
  } catch (_) {
    toast('Could not open the folder picker.');
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    Updater.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    }).catchError((_) {});
  }

  Future<void> _export() async {
    try {
      await Store.i.saveNow();
      final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(Store.i.exportData())));
      final d = DateTime.now();
      final name = 'moksh-player-backup-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';
      final saved = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'application/json', dialogTitle: 'Save backup');
      if (saved != null) toast('Backup saved');
    } catch (e) {
      toast('Could not save the backup.');
    }
  }

  Future<void> _import() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.any, dialogTitle: 'Pick a Moksh Player backup');
      if (files.isEmpty) return;
      final text = utf8.decode(await files.first.readAsBytes());
      await Store.i.importData(text);
      toast('Backup restored. Likes and playlists merged.');
    } on FormatException catch (e) {
      toast(e.message);
    } catch (_) {
      toast('That file could not be read as a backup.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([Store.i, Player.i]),
        builder: (context, _) {
          final s = Store.i;
          return ListView(children: [
            const SectionTitle('App'),
            const UpdateTile(),
            const SectionTitle('Your music'),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sync library now'),
              subtitle: Text(s.scanning
                  ? 'Scanning...'
                  : '${s.library.length} songs${s.lastScan == null ? '' : ' · last synced ${TimeOfDay.fromDateTime(s.lastScan!).format(context)}'}'),
              trailing: s.scanning ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
              onTap: s.scanning ? null : s.rescan,
            ),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('Import songs'),
              subtitle: const Text('Copy audio files into Moksh Player'),
              onTap: () => importSongs(context),
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Add a music folder'),
              subtitle: const Text('Music, Download and Documents are always scanned'),
              onTap: () => addMusicFolder(context),
            ),
            for (final f in s.extraFolders)
              ListTile(
                contentPadding: const EdgeInsets.only(left: 56, right: 8),
                title: Text(f.replaceFirst('/storage/emulated/0/', ''), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(icon: const Icon(Icons.close), tooltip: 'Stop scanning this folder', onPressed: () => s.removeFolder(f)),
              ),
            ListTile(
              leading: const Icon(Icons.folder_zip_outlined),
              title: const Text('Import a ZIP as an album'),
              onTap: () => importZip(context),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Shortest song'),
              subtitle: Text('Audio shorter than ${s.minSongSeconds} seconds goes to Other audio (${s.clips.length} now)'),
              trailing: DropdownButton<int>(
                value: s.minSongSeconds,
                underline: const SizedBox.shrink(),
                items: const [30, 45, 60, 90, 120].map((v) => DropdownMenuItem(value: v, child: Text('$v s'))).toList(),
                onChanged: (v) {
                  if (v != null) s.setMinSongSeconds(v);
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_play),
              title: const Text('Import a playlist'),
              subtitle: const Text('Paste a Spotify song list or load an Exportify CSV'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportPlaylistScreen())),
            ),
            const SectionTitle('Playback'),
            SwitchListTile(
              secondary: const Icon(Icons.all_inclusive),
              title: const Text('Autoplay'),
              subtitle: const Text('Keep playing similar songs when your queue ends'),
              value: Player.i.autoplay,
              onChanged: Player.i.setAutoplay,
            ),
            const SectionTitle('Listening stats'),
            ListTile(
              leading: const Icon(Icons.bar_chart_rounded),
              title: const Text('Stats'),
              subtitle: const Text('Minutes listened, top songs and artists'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WrappedScreen())),
            ),
            const SectionTitle('Backup'),
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('Back up likes and playlists'),
              subtitle: const Text('Save a file you can restore on a new phone'),
              onTap: _export,
            ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('Restore from backup'),
              onTap: _import,
            ),
            const SectionTitle('About'),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Moksh Player'),
              subtitle: Text(_version.isEmpty ? '' : 'Version $_version'),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Text(
                'Your songs play fully offline. When online, suggestions come from Deezer (30 second previews) and '
                'Audius (full songs that artists share for free, no ads). Lyrics come from LRCLIB. Your listening stats stay on this phone. '
                'Nothing from your phone is uploaded.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// "Check for updates" with download progress and a fallback to the browser.
class UpdateTile extends StatefulWidget {
  const UpdateTile({super.key});
  @override
  State<UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<UpdateTile> {
  bool _checking = false;
  String? _status;
  int? _progress;

  Future<void> _check() async {
    if (_checking || _progress != null) return;
    setState(() {
      _checking = true;
      _status = 'Checking...';
    });
    try {
      final u = await Updater.check();
      if (!mounted) return;
      if (u == null) {
        setState(() => _status = 'You have the latest version');
        return;
      }
      setState(() => _status = '${u.version} is available');
      final go = await confirm(context, 'Update available', 'Version ${u.version} is ready. Download and install it now? Your songs, likes and playlists are kept.', action: 'Update');
      if (go) _install(u);
    } catch (e) {
      if (mounted) setState(() => _status = e.toString());
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _install(UpdateInfo u) {
    setState(() => _progress = 0);
    try {
      Updater.install(u).listen(
        (ev) {
          if (!mounted) return;
          switch (ev.status) {
            case OtaStatus.DOWNLOADING:
              setState(() {
                _progress = int.tryParse(ev.value ?? '') ?? _progress;
                _status = 'Downloading $_progress%';
              });
            case OtaStatus.INSTALLING:
            case OtaStatus.INSTALLATION_DONE:
              setState(() {
                _progress = null;
                _status = 'Opening installer... tap Update';
              });
            case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
              setState(() {
                _progress = null;
                _status = 'Allow "Install unknown apps" for Moksh Player, then tap again';
              });
            default:
              _fallback(u);
          }
        },
        onError: (_) => _fallback(u),
      );
    } catch (_) {
      _fallback(u);
    }
  }

  void _fallback(UpdateInfo u) {
    if (!mounted) return;
    setState(() {
      _progress = null;
      _status = 'Opening download page in your browser';
    });
    Updater.openInBrowser(u.apkUrl);
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.system_update),
      title: const Text('Check for updates'),
      subtitle: _status == null
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_status!),
              if (_progress != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: LinearProgressIndicator(value: _progress! / 100, color: AppColors.green),
                ),
            ]),
      trailing: _checking ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
      onTap: _check,
    );
  }
}

class ImportPlaylistScreen extends StatefulWidget {
  const ImportPlaylistScreen({super.key});
  @override
  State<ImportPlaylistScreen> createState() => _ImportPlaylistScreenState();
}

class _ImportPlaylistScreenState extends State<ImportPlaylistScreen> {
  final _name = TextEditingController(text: 'Imported playlist');
  final _text = TextEditingController();
  List<Track>? _matched;
  List<String> _missing = [];

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadCsv() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.any, dialogTitle: 'Pick a CSV or text file');
      if (files.isEmpty) return;
      final f = files.first;
      _text.text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
      _name.text = f.name.replaceFirst(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' ');
      _match();
    } catch (_) {
      toast('Could not read that file.');
    }
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if ((d?.text ?? '').isEmpty) {
      toast('Clipboard is empty');
      return;
    }
    _text.text = d!.text!;
    _match();
  }

  void _match() {
    final (m, miss) = Store.i.matchLines(_text.text);
    setState(() {
      _matched = m;
      _missing = miss;
    });
  }

  void _save() {
    final m = _matched;
    if (m == null || m.isEmpty) return;
    final name = _name.text.trim().isEmpty ? 'Imported playlist' : _name.text.trim();
    final p = Store.i.createPlaylist(name);
    for (final t in m) {
      Store.i.addToPlaylist(p, t);
    }
    toast('Created "$name" with ${m.length} songs');
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => CollectionScreen.playlist(p)));
  }

  @override
  Widget build(BuildContext context) {
    final m = _matched;
    return Scaffold(
      appBar: AppBar(title: const Text('Import playlist')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
          'Matches songs you already have on your phone. Paste one song per line like "Song - Artist", '
          'or load a CSV exported from Spotify with a tool such as Exportify.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 16),
        TextField(controller: _name, style: const TextStyle(color: Colors.black), decoration: const InputDecoration(labelText: 'Playlist name')),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          minLines: 5,
          maxLines: 10,
          style: const TextStyle(color: Colors.black, fontSize: 13),
          decoration: const InputDecoration(hintText: 'Kesariya - Arijit Singh\nBlinding Lights - The Weeknd'),
          onChanged: (_) => setState(() => _matched = null),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PillButton('Paste', filled: false, icon: Icons.content_paste, onPressed: _paste),
          PillButton('Load CSV', filled: false, icon: Icons.upload_file, onPressed: _loadCsv),
          PillButton('Match songs', onPressed: _text.text.trim().isEmpty ? null : _match),
        ]),
        if (m != null) ...[
          const SizedBox(height: 20),
          Text('Found ${m.length} of ${m.length + _missing.length} on your phone', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 8),
          if (m.isNotEmpty) PillButton('Create playlist', icon: Icons.check, onPressed: _save),
          for (final t in m.take(50))
            ListTile(contentPadding: EdgeInsets.zero, leading: Artwork(t.art), title: Text(t.title), subtitle: Text(t.artist)),
          if (_missing.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Not on your phone', style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
            for (final x in _missing.take(50)) Text('· $x', style: const TextStyle(color: AppColors.muted)),
          ],
        ],
      ]),
    );
  }
}
