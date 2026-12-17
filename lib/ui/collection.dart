import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'select_tools.dart';
import 'theme.dart';
import 'widgets.dart';

enum CollectionKind { liked, playlist, artist, album, custom }

/// One screen for Liked Songs, playlists, artists, albums and lists.
class CollectionScreen extends StatefulWidget {
  final CollectionKind kind;
  final String? name;
  final Playlist? playlist;
  final List<Track>? tracks;
  final String? subtitle;

  const CollectionScreen._(this.kind, {this.name, this.playlist, this.tracks, this.subtitle});
  factory CollectionScreen.liked() => const CollectionScreen._(CollectionKind.liked);
  factory CollectionScreen.playlist(Playlist p) => CollectionScreen._(CollectionKind.playlist, playlist: p);
  factory CollectionScreen.artist(String a) => CollectionScreen._(CollectionKind.artist, name: a);
  factory CollectionScreen.album(String a) => CollectionScreen._(CollectionKind.album, name: a);
  factory CollectionScreen.custom(String title, List<Track> tracks, {String? subtitle}) =>
      CollectionScreen._(CollectionKind.custom, name: title, tracks: tracks, subtitle: subtitle);

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  bool editing = false;
  String filter = '';
  bool showFilter = false;

  List<Track> _tracks() {
    final s = Store.i;
    switch (widget.kind) {
      case CollectionKind.liked:
        return s.likedTracks;
      case CollectionKind.playlist:
        return s.playlistTracks(widget.playlist!);
      case CollectionKind.artist:
        return s.library.where((t) => t.artist == widget.name).toList();
      case CollectionKind.album:
        return s.library.where((t) => t.albumKey == widget.name).toList();
      case CollectionKind.custom:
        return widget.tracks!;
    }
  }

  String get _title => switch (widget.kind) {
        CollectionKind.liked => 'Liked Songs',
        CollectionKind.playlist => widget.playlist!.name,
        _ => widget.name ?? '',
      };

  Widget _art(List<Track> tracks) => switch (widget.kind) {
        CollectionKind.liked => const LikedArt(size: 180),
        CollectionKind.playlist => PlaylistArt(widget.playlist!, size: 180),
        CollectionKind.artist => ClipOval(child: Artwork(tracks.firstOrNull?.art, size: 180, radius: 0, icon: Icons.person)),
        _ => Artwork(tracks.firstOrNull?.art, size: 180),
      };

  void _addSongs() => Navigator.push(context, MaterialPageRoute(builder: (_) => AddSongsScreen(widget.playlist!)));

  Future<void> _playlistMenu() async {
    final p = widget.playlist!;
    await showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Rename'),
            onTap: () async {
              Navigator.pop(ctx);
              final n = await promptText(context, title: 'Rename playlist', initial: p.name);
              if (n != null) Store.i.renamePlaylist(p, n);
            },
          ),
          ListTile(
            leading: const Icon(Icons.swap_vert),
            title: const Text('Edit order'),
            onTap: () {
              Navigator.pop(ctx);
              setState(() => editing = true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Delete playlist'),
            onTap: () async {
              Navigator.pop(ctx);
              final ok = await confirm(context, 'Delete playlist?', '"${p.name}" will be deleted. Your songs stay on your phone.');
              if (!ok) return;
              Store.i.deletePlaylist(p);
              if (mounted) Navigator.pop(context);
              toast('Playlist deleted');
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        if (widget.kind == CollectionKind.playlist && !Store.i.playlists.contains(widget.playlist)) {
          return const Scaffold(body: SizedBox.shrink());
        }
        final all = _tracks();
        final f = normalize(filter);
        final tracks = f.isEmpty
            ? all
            : all.where((t) => normalize('${t.title} ${t.artist} ${t.album}').contains(f)).toList();
        final totalMs = all.fold<int>(0, (a, t) => a + t.durationMs);
        final isPlaylist = widget.kind == CollectionKind.playlist;

        return Scaffold(
          appBar: AppBar(
            title: Text(editing ? 'Edit order' : _title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if (editing)
                TextButton(onPressed: () => setState(() => editing = false), child: const Text('Done'))
              else ...[
                IconButton(
                  icon: Icon(showFilter ? Icons.search_off : Icons.search),
                  tooltip: 'Find in list',
                  onPressed: () => setState(() {
                    showFilter = !showFilter;
                    if (!showFilter) filter = '';
                  }),
                ),
                if (isPlaylist) IconButton(icon: const Icon(Icons.more_vert), onPressed: _playlistMenu),
              ],
            ],
          ),
          body: CustomScrollView(
            slivers: [
              if (!editing)
                SliverToBoxAdapter(
                  child: Column(children: [
                    if (showFilter)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: TextField(
                          autofocus: true,
                          style: const TextStyle(color: Colors.black),
                          decoration: const InputDecoration(hintText: 'Find in list', prefixIcon: Icon(Icons.search, color: Colors.black54)),
                          onChanged: (v) => setState(() => filter = v),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Center(child: _art(all)),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            [
                              widget.subtitle ?? '${all.length} ${all.length == 1 ? 'song' : 'songs'}',
                              if (totalMs > 0) fmtDuration(Duration(milliseconds: totalMs)),
                            ].join(' · '),
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.shuffle, color: AppColors.muted),
                          tooltip: 'Shuffle play',
                          onPressed: tracks.isEmpty ? null : () => Player.i.play(tracks, shuffleAll: true),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 56,
                          height: 56,
                          child: FloatingActionButton(
                            heroTag: null,
                            elevation: 0,
                            backgroundColor: AppColors.green,
                            shape: const CircleBorder(),
                            onPressed: tracks.isEmpty ? null : () => Player.i.play(tracks),
                            child: const Icon(Icons.play_arrow, color: Colors.black, size: 32),
                          ),
                        ),
                      ]),
                    ),
                    if (isPlaylist)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        child: Row(children: [
                          PillButton('Add songs', filled: false, icon: Icons.add, onPressed: _addSongs),
                          const SizedBox(width: 8),
                          if (all.length > 1)
                            PillButton('Edit order', filled: false, icon: Icons.swap_vert, onPressed: () => setState(() => editing = true)),
                        ]),
                      ),
                    const SizedBox(height: 8),
                  ]),
                ),
              if (all.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: widget.kind == CollectionKind.liked ? Icons.favorite_border : Icons.music_note,
                    title: widget.kind == CollectionKind.liked ? 'Songs you like will appear here' : "Let's find some songs",
                    body: widget.kind == CollectionKind.liked
                        ? 'Tap the heart on any song to save it here.'
                        : 'Add songs from your library to this playlist.',
                    action: isPlaylist ? PillButton('Add songs', icon: Icons.add, onPressed: _addSongs) : null,
                  ),
                )
              else if (editing && isPlaylist)
                SliverReorderableList(
                  itemCount: all.length,
                  onReorderItem: (a, b) => Store.i.reorderPlaylist(widget.playlist!, a, b),
                  itemBuilder: (context, i) {
                    final t = all[i];
                    return Material(
                      key: ValueKey('${t.id}#$i'),
                      color: AppColors.bg,
                      child: ListTile(
                        leading: IconButton(
                          icon: const Icon(Icons.remove_circle, color: Colors.redAccent),
                          onPressed: () => Store.i.removeFromPlaylist(widget.playlist!, widget.playlist!.trackIds.indexOf(t.id)),
                        ),
                        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                      ),
                    );
                  },
                )
              else
                SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, i) => TrackTile(
                    tracks[i],
                    showArt: widget.kind != CollectionKind.album,
                    playlist: widget.playlist,
                    playlistIndex: isPlaylist ? widget.playlist!.trackIds.indexOf(tracks[i].id) : null,
                    onTap: () => Player.i.play(tracks, index: i),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        );
      },
    );
  }
}
