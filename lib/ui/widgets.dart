import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'collection.dart';
import 'theme.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String msg) {
  final m = messengerKey.currentState;
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}

/// Cover art from a local cache file or a URL, with a clean placeholder.
class Artwork extends StatelessWidget {
  final String? art;
  final double size;
  final double radius;
  final IconData icon;
  const Artwork(this.art, {super.key, this.size = 48, this.radius = 4, this.icon = Icons.music_note});

  @override
  Widget build(BuildContext context) {
    final ph = Container(
      width: size,
      height: size,
      color: AppColors.card,
      child: Icon(icon, color: AppColors.muted, size: size * 0.45),
    );
    Widget img = ph;
    final a = art;
    final cache = (size * MediaQuery.devicePixelRatioOf(context)).round();
    if (a != null && a.startsWith('http')) {
      img = CachedNetworkImage(
        imageUrl: a,
        width: size,
        height: size,
        fit: BoxFit.cover,
        memCacheWidth: cache,
        placeholder: (_, _) => ph,
        errorWidget: (_, _, _) => ph,
        fadeInDuration: const Duration(milliseconds: 150),
      );
    } else if (a != null) {
      img = Image.file(File(a),
          width: size, height: size, fit: BoxFit.cover, cacheWidth: cache, gaplessPlayback: true,
          errorBuilder: (_, _, _) => ph);
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: SizedBox(width: size, height: size, child: img));
  }
}

class LikedArt extends StatelessWidget {
  final double size;
  const LikedArt({super.key, this.size = 48});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          gradient: const LinearGradient(colors: [Color(0xFF450AF5), Color(0xFFC4EFD9)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Icon(Icons.favorite, color: Colors.white, size: size * 0.45),
      );
}

/// A song row. Highlights the song that is playing now.
/// Swipe right to add it to the queue, like Spotify.
class TrackTile extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showArt;
  final Playlist? playlist;
  final int? playlistIndex;
  final bool? selected; // non-null = selection mode
  final VoidCallback? onLongPress;
  const TrackTile(this.track,
      {super.key, required this.onTap, this.trailing, this.showArt = true, this.playlist, this.playlistIndex, this.selected, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final tile = ListenableBuilder(
      listenable: Listenable.merge([Player.i, Store.i]),
      builder: (context, _) {
        final playing = Player.i.current?.id == track.id;
        final liked = Store.i.isLiked(track.id);
        return ListTile(
          onTap: onTap,
          onLongPress: onLongPress ?? () => showTrackMenu(context, track, playlist: playlist, playlistIndex: playlistIndex),
          selected: selected ?? false,
          selectedTileColor: Colors.white10,
          leading: selected != null
              ? Icon(selected! ? Icons.check_circle : Icons.radio_button_unchecked, color: selected! ? AppColors.green : AppColors.muted)
              : (showArt ? Artwork(track.art) : null),
          title: Text(track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: playing ? AppColors.green : Colors.white, fontWeight: FontWeight.w500)),
          subtitle: Row(children: [
            if (liked) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.favorite, size: 13, color: AppColors.green)),
            if (track.remote)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(track.previewOnly ? Icons.timer_outlined : Icons.cloud_outlined, size: 13, color: AppColors.muted),
              ),
            Expanded(
              child: Text(
                track.previewOnly ? '${track.artist} · 30s preview' : track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
          trailing: selected != null
              ? null
              : trailing ??
                  IconButton(
                    icon: const Icon(Icons.more_vert, color: AppColors.muted),
                    tooltip: 'More options',
                    onPressed: () => showTrackMenu(context, track, playlist: playlist, playlistIndex: playlistIndex),
                  ),
        );
      },
    );
    if (selected != null) return tile;
    return Dismissible(
      key: ValueKey('swipe-${track.id}-${playlistIndex ?? ''}'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.25},
      confirmDismiss: (_) async {
        HapticFeedback.mediumImpact();
        Player.i.addToQueue(track);
        return false; // the row stays, the song goes to the queue
      },
      background: Container(
        color: AppColors.green,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        child: const Row(children: [
          Icon(Icons.queue_music, color: Colors.black),
          SizedBox(width: 8),
          Text('Add to queue', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
        ]),
      ),
      child: tile,
    );
  }
}

Future<void> showTrackMenu(BuildContext context, Track t, {Playlist? playlist, int? playlistIndex}) {
  final nav = Navigator.of(context);
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) {
      final liked = Store.i.isLiked(t.id);
      final isClip = Store.i.clips.any((c) => c.id == t.id);
      void close() => Navigator.pop(ctx);
      Widget item(IconData icon, String label, VoidCallback onTap, {Color? color}) =>
          ListTile(leading: Icon(icon, color: color), title: Text(label), onTap: () {
            close();
            onTap();
          });
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: Artwork(t.art, size: 52),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Divider(height: 1, color: Colors.white12),
              item(liked ? Icons.favorite : Icons.favorite_border, liked ? 'Remove from Liked Songs' : 'Add to Liked Songs', () {
                Store.i.toggleLike(t);
                toast(liked ? 'Removed from Liked Songs' : 'Added to Liked Songs');
              }, color: liked ? AppColors.green : null),
              item(Icons.playlist_add, 'Add to playlist', () => showAddToPlaylist(nav.context, [t])),
              if (playlist != null && playlistIndex != null && playlistIndex >= 0)
                item(Icons.remove_circle_outline, 'Remove from this playlist', () {
                  Store.i.removeFromPlaylist(playlist, playlistIndex);
                  toast('Removed from ${playlist.name}');
                }),
              item(Icons.queue_play_next, 'Play next', () => Player.i.playNext(t)),
              item(Icons.queue_music, 'Add to queue', () => Player.i.addToQueue(t)),
              item(Icons.radio, 'Start radio', () => Player.i.startRadio(t)),
              if (!t.remote) ...[
                item(Icons.person_outline, 'Go to artist', () => nav.push(MaterialPageRoute(builder: (_) => CollectionScreen.artist(t.artist)))),
                item(Icons.album_outlined, 'Go to album', () => nav.push(MaterialPageRoute(builder: (_) => CollectionScreen.album(t.albumKey)))),
                item(Icons.edit_outlined, 'Edit song info', () => showEditTrack(nav.context, [t])),
                if (isClip)
                  item(Icons.music_note, 'This is a song (show in library)', () {
                    Store.i.markAsSong(t, true);
                    toast('Moved to your songs');
                  })
                else
                  item(Icons.visibility_off_outlined, 'Not a song (move to Other audio)', () {
                    Store.i.markAsSong(t, false);
                    toast('Moved to Other audio');
                  }),
              ],
            ]),
          ),
        ),
      );
    },
  );
}

/// Edit title, artist or album. With several songs, only the album is set.
Future<void> showEditTrack(BuildContext context, List<Track> tracks) async {
  if (tracks.isEmpty) return;
  final one = tracks.length == 1 ? tracks.first : null;
  final title = TextEditingController(text: one?.title ?? '');
  final artist = TextEditingController(text: one?.artist ?? '');
  final albums = Store.i.byAlbum.keys.where((a) => a != 'Unknown album').toList();
  final album = TextEditingController(text: one?.album ?? '');
  final ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(one == null ? 'Set album for ${tracks.length} songs' : 'Edit song info'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (one != null) ...[
            TextField(controller: title, style: const TextStyle(color: Colors.black), decoration: const InputDecoration(labelText: 'Title')),
            const SizedBox(height: 10),
            TextField(controller: artist, style: const TextStyle(color: Colors.black), decoration: const InputDecoration(labelText: 'Artist')),
            const SizedBox(height: 10),
          ],
          TextField(controller: album, style: const TextStyle(color: Colors.black), decoration: const InputDecoration(labelText: 'Album')),
          if (albums.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final a in albums.take(12))
                ActionChip(label: Text(a, overflow: TextOverflow.ellipsis), onPressed: () => album.text = a),
            ]),
          ],
          const SizedBox(height: 8),
          const Text('Saved in the app. Your music files are not changed.', style: TextStyle(color: AppColors.muted, fontSize: 12)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ),
  );
  if (ok != true) return;
  if (one != null) {
    Store.i.editTrack(one,
        title: title.text.trim().isEmpty ? null : title.text,
        artist: artist.text.trim().isEmpty ? null : artist.text,
        album: album.text);
    toast('Saved');
  } else {
    Store.i.setAlbum(tracks, album.text);
    toast(album.text.trim().isEmpty ? 'Album cleared' : 'Moved ${tracks.length} songs to ${album.text.trim()}');
  }
}

Future<void> showAddToPlaylist(BuildContext context, List<Track> tracks) {
  final t = tracks.first;
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
        child: ListenableBuilder(
          listenable: Store.i,
          builder: (ctx, _) => ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Add to playlist', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(4)),
                child: const Icon(Icons.add),
              ),
              title: const Text('New playlist'),
              onTap: () async {
                final name = await promptText(ctx, title: 'Name your playlist', initial: 'My playlist #${Store.i.playlists.length + 1}');
                if (name == null) return;
                final p = Store.i.createPlaylist(name);
                for (final x in tracks) {
                  Store.i.addToPlaylist(p, x);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                toast('Added to ${p.name}');
              },
            ),
            for (final p in Store.i.playlists)
              ListTile(
                leading: PlaylistArt(p),
                title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${p.trackIds.length} songs'),
                trailing: tracks.length == 1 && p.trackIds.contains(t.id) ? const Icon(Icons.check_circle, color: AppColors.green) : null,
                onTap: () {
                  var added = 0;
                  for (final x in tracks) {
                    if (Store.i.addToPlaylist(p, x)) added++;
                  }
                  Navigator.pop(ctx);
                  toast(added == 0 ? 'Already in ${p.name}' : 'Added ${added == 1 ? '' : '$added songs '}to ${p.name}');
                },
              ),
          ]),
        ),
      ),
    ),
  );
}

class PlaylistArt extends StatelessWidget {
  final Playlist p;
  final double size;
  const PlaylistArt(this.p, {super.key, this.size = 48});
  @override
  Widget build(BuildContext context) {
    final arts = Store.i.playlistTracks(p).map((t) => t.art).whereType<String>().toSet().take(4).toList();
    if (arts.length < 4) return Artwork(arts.firstOrNull, size: size, icon: Icons.queue_music);
    final h = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(children: [
          Row(children: [Artwork(arts[0], size: h, radius: 0), Artwork(arts[1], size: h, radius: 0)]),
          Row(children: [Artwork(arts[2], size: h, radius: 0), Artwork(arts[3], size: h, radius: 0)]),
        ]),
      ),
    );
  }
}

Future<String?> promptText(BuildContext context, {required String title, String initial = '', String action = 'Save'}) {
  final ctrl = TextEditingController(text: initial);
  ctrl.selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) {
      void submit() {
        final v = ctrl.text.trim();
        if (v.isEmpty) return;
        Navigator.pop(ctx, v);
      }

      return AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 60,
          style: const TextStyle(color: Colors.black),
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: submit, child: Text(action)),
        ],
      );
    },
  );
}

Future<bool> confirm(BuildContext context, String title, String body, {String action = 'Delete'}) async {
  final r = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return r ?? false;
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? action;
  const SectionTitle(this.text, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 8, 10),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
          ?action,
        ]),
      );
}

/// Horizontal row of square cards, like Spotify's home shelves.
class Shelf extends StatelessWidget {
  final List<Track> tracks;
  final void Function(int index) onTap;
  const Shelf({super.key, required this.tracks, required this.onTap});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: tracks.length,
          separatorBuilder: (_, _) => const SizedBox(width: 14),
          itemBuilder: (context, i) {
            final t = tracks[i];
            return GestureDetector(
              onTap: () => onTap(i),
              onLongPress: () => showTrackMenu(context, t),
              child: SizedBox(
                width: 140,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Artwork(t.art, size: 140, radius: 6),
                  const SizedBox(height: 8),
                  Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(t.previewOnly ? '${t.artist} · preview' : t.artist,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
            );
          },
        ),
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: AppColors.muted),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}

class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final IconData? icon;
  const PillButton(this.label, {super.key, this.onPressed, this.filled = true, this.icon});
  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 22, vertical: 12)),
      backgroundColor: WidgetStatePropertyAll(filled ? AppColors.green : Colors.transparent),
      foregroundColor: WidgetStatePropertyAll(filled ? Colors.black : Colors.white),
      side: WidgetStatePropertyAll(filled ? BorderSide.none : const BorderSide(color: Colors.white54)),
    );
    final text = Text(label, style: const TextStyle(fontWeight: FontWeight.w700));
    return icon == null
        ? TextButton(style: style, onPressed: onPressed, child: text)
        : TextButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 20), label: text);
  }
}
