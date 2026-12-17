import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'collection.dart';
import 'home.dart';
import 'select_tools.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

enum LibFilter { playlists, albums, artists, songs, other }

enum SongSort { title, artist, added }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  LibFilter filter = LibFilter.playlists;
  SongSort sort = SongSort.title;
  Set<String>? selection; // non-null while selecting songs

  Future<void> _create() async {
    final name = await promptText(context, title: 'Name your playlist', initial: 'My playlist #${Store.i.playlists.length + 1}', action: 'Create');
    if (name == null || !mounted) return;
    final p = Store.i.createPlaylist(name);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.playlist(p)));
  }

  void _addMenu() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      builder: (ctx) {
        Widget item(IconData i, String t, String? sub, VoidCallback f) => ListTile(
              leading: Icon(i),
              title: Text(t),
              subtitle: sub == null ? null : Text(sub),
              onTap: () {
                Navigator.pop(ctx);
                f();
              },
            );
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            item(Icons.playlist_add, 'New playlist', null, _create),
            item(Icons.file_download_outlined, 'Import songs', 'Pick audio files from your phone', () => importSongs(context)),
            item(Icons.folder_zip_outlined, 'Import a ZIP as an album', 'Every song in the ZIP becomes one album', () => importZip(context)),
            item(Icons.create_new_folder_outlined, 'Add a music folder', null, () => addMusicFolder(context)),
            item(Icons.playlist_play, 'Import a playlist', 'Paste a Spotify song list or load a CSV',
                () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportPlaylistScreen()))),
          ]),
        );
      },
    );
  }

  String _label(LibFilter f) => switch (f) {
        LibFilter.playlists => 'Playlists',
        LibFilter.albums => 'Albums',
        LibFilter.artists => 'Artists',
        LibFilter.songs => 'Songs',
        LibFilter.other => 'Other audio',
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final s = Store.i;
        final selecting = selection != null;
        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && selecting) setState(() => selection = null);
          },
          child: Scaffold(
            appBar: AppBar(
              leading: selecting ? IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => selection = null)) : null,
              title: Text(selecting ? '${selection!.length} selected' : 'Your Library'),
              actions: [
                if (!selecting) IconButton(icon: const Icon(Icons.add), tooltip: 'Create or import', onPressed: _addMenu),
                if (selecting)
                  TextButton(
                    onPressed: () => setState(() {
                      final list = filter == LibFilter.other ? s.clips : s.library;
                      selection = selection!.length == list.length ? {} : list.map((t) => t.id).toSet();
                    }),
                    child: const Text('All'),
                  ),
              ],
            ),
            body: Column(children: [
              if (!selecting)
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    children: [
                      for (final f in LibFilter.values)
                        if (f != LibFilter.other || s.clips.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(f == LibFilter.other ? '${_label(f)} (${s.clips.length})' : _label(f)),
                              selected: filter == f,
                              showCheckmark: false,
                              labelStyle: TextStyle(color: filter == f ? Colors.black : Colors.white, fontWeight: FontWeight.w600),
                              onSelected: (_) => setState(() => filter = f),
                            ),
                          ),
                    ],
                  ),
                ),
              if (s.scanning) const LinearProgressIndicator(minHeight: 2, color: AppColors.green),
              Expanded(
                child: RefreshIndicator(color: AppColors.green, onRefresh: s.rescan, child: _body(s)),
              ),
            ]),
            bottomNavigationBar: selecting
                ? SelectionBar(
                    selected: selection!.map(s.byId).whereType<Track>().toList(),
                    allowHide: filter != LibFilter.other,
                    onDone: () => setState(() => selection = null),
                  )
                : null,
          ),
        );
      },
    );
  }

  Widget _body(Store s) {
    if (s.library.isEmpty && s.clips.isEmpty && filter != LibFilter.playlists && !s.scanning) {
      return ListView(children: const [SizedBox(height: 60), NoMusicState()]);
    }
    switch (filter) {
      case LibFilter.playlists:
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          ListTile(
            leading: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(4)),
              child: const Icon(Icons.add, size: 30, color: Colors.black),
            ),
            title: const Text('Create playlist', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Then tap "Add songs"'),
            onTap: _create,
          ),
          ListTile(
            leading: const LikedArt(size: 56),
            title: const Text('Liked Songs', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('Playlist · ${s.liked.length} songs'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.liked())),
          ),
          for (final p in s.playlists)
            ListTile(
              leading: PlaylistArt(p, size: 56),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('Playlist · ${p.trackIds.length} songs'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.playlist(p))),
            ),
        ]);
      case LibFilter.albums:
        final m = s.byAlbum.entries.toList()..sort((a, b) => (a.key == 'Unknown album' ? 1 : 0) - (b.key == 'Unknown album' ? 1 : 0));
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 16, crossAxisSpacing: 16, childAspectRatio: 0.78),
          itemCount: m.length,
          itemBuilder: (context, i) {
            final e = m[i];
            final art = e.value.map((t) => t.art).whereType<String>().firstOrNull;
            return GestureDetector(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.album(e.key))),
              child: LayoutBuilder(
                builder: (context, c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Artwork(art, size: c.maxWidth, radius: 6, icon: Icons.album),
                  const SizedBox(height: 6),
                  Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${e.value.first.artist} · ${e.value.length} songs',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
            );
          },
        );
      case LibFilter.artists:
        final m = s.byArtist.entries.toList();
        return ListView.builder(
          itemCount: m.length,
          itemBuilder: (_, i) => ListTile(
            leading: ClipOval(child: Artwork(m[i].value.first.art, size: 56, radius: 0, icon: Icons.person)),
            title: Text(m[i].key, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${m[i].value.length} songs'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.artist(m[i].key))),
          ),
        );
      case LibFilter.songs:
      case LibFilter.other:
        final other = filter == LibFilter.other;
        final songs = [...(other ? s.clips : s.library)];
        switch (sort) {
          case SongSort.title:
            break;
          case SongSort.artist:
            songs.sort((a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
          case SongSort.added:
            songs.sort((a, b) => b.addedAt.compareTo(a.addedAt));
        }
        return ListView.builder(
          itemCount: songs.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              if (selection != null) return const SizedBox(height: 4);
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (other)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Text('Clips, voice notes, Instagram and WhatsApp audio and sound effects are kept here, out of your songs. '
                        'Tap ⋮ and "This is a song" to move one back. Change the rule in Settings.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                  child: Row(children: [
                    PopupMenuButton<SongSort>(
                      initialValue: sort,
                      onSelected: (v) => setState(() => sort = v),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: SongSort.title, child: Text('Title')),
                        PopupMenuItem(value: SongSort.artist, child: Text('Artist')),
                        PopupMenuItem(value: SongSort.added, child: Text('Recently added')),
                      ],
                      child: Row(children: [
                        const Icon(Icons.swap_vert, size: 18),
                        const SizedBox(width: 4),
                        Text(switch (sort) {
                          SongSort.title => 'Title',
                          SongSort.artist => 'Artist',
                          SongSort.added => 'Recently added',
                        }),
                      ]),
                    ),
                    const Spacer(),
                    Text('${songs.length}', style: const TextStyle(color: AppColors.muted)),
                    TextButton(onPressed: songs.isEmpty ? null : () => setState(() => selection = {}), child: const Text('Select')),
                    if (!other)
                      IconButton(
                        icon: const Icon(Icons.shuffle, color: AppColors.green),
                        tooltip: 'Shuffle all',
                        onPressed: songs.isEmpty ? null : () => Player.i.play(songs, shuffleAll: true),
                      ),
                  ]),
                ),
                if (!other && songs.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Text('Tip: swipe a song right to add it to your queue', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                  ),
              ]);
            }
            final t = songs[i - 1];
            final sel = selection;
            return TrackTile(
              t,
              selected: sel?.contains(t.id),
              onTap: sel != null
                  ? () => setState(() {
                        if (!sel.remove(t.id)) sel.add(t.id);
                      })
                  : () => Player.i.play(songs, index: i - 1),
              onLongPress: sel != null ? null : () => setState(() => selection = {t.id}),
            );
          },
        );
    }
  }
}
