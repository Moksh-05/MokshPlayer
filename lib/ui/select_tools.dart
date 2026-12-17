import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'theme.dart';
import 'widgets.dart';

/// Bottom bar shown while songs are selected.
class SelectionBar extends StatelessWidget {
  final List<Track> selected;
  final VoidCallback onDone;
  final bool allowHide;
  const SelectionBar({super.key, required this.selected, required this.onDone, this.allowHide = true});

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData i, String label, VoidCallback f) => Expanded(
          child: InkWell(
            onTap: selected.isEmpty
                ? null
                : () {
                    f();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(i, color: selected.isEmpty ? Colors.white30 : Colors.white),
                const SizedBox(height: 2),
                Text(label, style: TextStyle(fontSize: 11, color: selected.isEmpty ? Colors.white30 : Colors.white)),
              ]),
            ),
          ),
        );
    return Material(
      color: AppColors.surface,
      child: SafeArea(
        top: false,
        child: Row(children: [
          btn(Icons.play_arrow, 'Play', () {
            Player.i.play(selected);
            onDone();
          }),
          btn(Icons.queue_music, 'Queue', () {
            Player.i.addAllToQueue(selected);
            onDone();
          }),
          btn(Icons.playlist_add, 'Playlist', () async {
            await showAddToPlaylist(context, selected);
            onDone();
          }),
          btn(Icons.album_outlined, 'Album', () async {
            await showEditTrack(context, selected);
            onDone();
          }),
          if (allowHide)
            btn(Icons.visibility_off_outlined, 'Not songs', () {
              Store.i.markManyAsClips(selected.where((t) => !t.remote));
              toast('Moved ${selected.length} to Other audio');
              onDone();
            }),
        ]),
      ),
    );
  }
}

/// Pick songs from your library to add to a playlist, with search.
class AddSongsScreen extends StatefulWidget {
  final Playlist playlist;
  const AddSongsScreen(this.playlist, {super.key});
  @override
  State<AddSongsScreen> createState() => _AddSongsScreenState();
}

class _AddSongsScreenState extends State<AddSongsScreen> {
  final _picked = <String>{};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final already = widget.playlist.trackIds.toSet();
    final list = _q.trim().isEmpty ? s.library : s.searchLibrary(_q);
    return Scaffold(
      appBar: AppBar(title: Text('Add to ${widget.playlist.name}', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            style: const TextStyle(color: Colors.black),
            decoration: const InputDecoration(hintText: 'Search your songs', prefixIcon: Icon(Icons.search, color: Colors.black54)),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const EmptyState(icon: Icons.search_off, title: 'No songs found', body: 'Try another word.')
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final t = list[i];
                    final inList = already.contains(t.id);
                    final on = inList || _picked.contains(t.id);
                    return ListTile(
                      leading: Artwork(t.art),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(inList ? 'Already in playlist' : t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Icon(on ? Icons.check_circle : Icons.add_circle_outline, color: on ? AppColors.green : AppColors.muted),
                      onTap: inList
                          ? null
                          : () => setState(() {
                                if (!_picked.remove(t.id)) _picked.add(t.id);
                              }),
                    );
                  },
                ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: PillButton(
            _picked.isEmpty ? 'Tap songs to add' : 'Add ${_picked.length} ${_picked.length == 1 ? 'song' : 'songs'}',
            onPressed: _picked.isEmpty
                ? null
                : () {
                    for (final id in _picked) {
                      final t = s.byId(id);
                      if (t != null) s.addToPlaylist(widget.playlist, t);
                    }
                    toast('Added ${_picked.length} to ${widget.playlist.name}');
                    Navigator.pop(context);
                  },
          ),
        ),
      ),
    );
  }
}
