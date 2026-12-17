import 'package:material_ui/material_ui.dart';

import '../services/player.dart';
import '../services/store.dart';
import 'collection.dart';
import 'home.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

enum LibFilter { playlists, artists, albums, songs }

enum SongSort { title, artist, added }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  LibFilter filter = LibFilter.playlists;
  SongSort sort = SongSort.title;

  Future<void> _create() async {
    final name = await promptText(context, title: 'Name your playlist', initial: 'My playlist #${Store.i.playlists.length + 1}', action: 'Create');
    if (name == null || !mounted) return;
    final p = Store.i.createPlaylist(name);
    Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.playlist(p)));
  }

  void _addMenu() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('New playlist'),
            onTap: () {
              Navigator.pop(ctx);
              _create();
            },
          ),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Import songs from phone'),
            subtitle: const Text('Pick audio files to add'),
            onTap: () {
              Navigator.pop(ctx);
              importSongs(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('Add a music folder'),
            onTap: () {
              Navigator.pop(ctx);
              addMusicFolder(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_play),
            title: const Text('Import a playlist (Spotify list or CSV)'),
            onTap: () {
              Navigator.pop(ctx);
              Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportPlaylistScreen()));
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your Library'),
        actions: [
          IconButton(icon: const Icon(Icons.add), tooltip: 'Add', onPressed: _addMenu),
        ],
      ),
      body: ListenableBuilder(
        listenable: Store.i,
        builder: (context, _) {
          final s = Store.i;
          return Column(children: [
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                children: [
                  for (final f in LibFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(switch (f) {
                          LibFilter.playlists => 'Playlists',
                          LibFilter.artists => 'Artists',
                          LibFilter.albums => 'Albums',
                          LibFilter.songs => 'Songs',
                        }),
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
              child: RefreshIndicator(
                color: AppColors.green,
                onRefresh: s.rescan,
                child: _body(s),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _body(Store s) {
    if (s.library.isEmpty && filter != LibFilter.playlists && !s.scanning) {
      return ListView(children: const [SizedBox(height: 60), NoMusicState()]);
    }
    switch (filter) {
      case LibFilter.playlists:
        return ListView(children: [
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
          ListTile(
            leading: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(4)),
              child: const Icon(Icons.add, size: 28),
            ),
            title: const Text('Create playlist'),
            onTap: _create,
          ),
          const SizedBox(height: 24),
        ]);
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
      case LibFilter.albums:
        final m = s.byAlbum.entries.toList();
        return ListView.builder(
          itemCount: m.length,
          itemBuilder: (_, i) => ListTile(
            leading: Artwork(m[i].value.first.art, size: 56, icon: Icons.album),
            title: Text(m[i].key, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('Album · ${m[i].value.first.artist}', maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.album(m[i].key))),
          ),
        );
      case LibFilter.songs:
        final songs = [...s.library];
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
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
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
                  Text('${songs.length} songs', style: const TextStyle(color: AppColors.muted)),
                  IconButton(
                    icon: const Icon(Icons.shuffle, color: AppColors.green),
                    tooltip: 'Shuffle all',
                    onPressed: songs.isEmpty ? null : () => Player.i.play(songs, shuffle: true),
                  ),
                ]),
              );
            }
            return TrackTile(songs[i - 1], onTap: () => Player.i.play(songs, index: i - 1));
          },
        );
    }
  }
}
