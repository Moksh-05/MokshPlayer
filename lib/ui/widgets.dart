import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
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
class TrackTile extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showArt;
  final Playlist? playlist;
  final int? playlistIndex;
  const TrackTile(this.track, {super.key, required this.onTap, this.trailing, this.showArt = true, this.playlist, this.playlistIndex});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Player.i, Store.i]),
      builder: (context, _) {
        final playing = Player.i.current?.id == track.id;
        final liked = Store.i.isLiked(track.id);
        return ListTile(
          onTap: onTap,
          onLongPress: () => showTrackMenu(context, track, playlist: playlist, playlistIndex: playlistIndex),
          leading: showArt ? Artwork(track.art) : null,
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
          trailing: trailing ??
              IconButton(
                icon: const Icon(Icons.more_vert, color: AppColors.muted),
                tooltip: 'More',
                onPressed: () => showTrackMenu(context, track, playlist: playlist, playlistIndex: playlistIndex),
              ),
        );
      },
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
      void close() => Navigator.pop(ctx);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: Artwork(t.art, size: 52),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              leading: Icon(liked ? Icons.favorite : Icons.favorite_border, color: liked ? AppColors.green : null),
              title: Text(liked ? 'Remove from Liked Songs' : 'Add to Liked Songs'),
              onTap: () {
                close();
                Store.i.toggleLike(t);
                toast(liked ? 'Removed from Liked Songs' : 'Added to Liked Songs');
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Add to playlist'),
              onTap: () {
                close();
                showAddToPlaylist(nav.context, t);
              },
            ),
            if (playlist != null && playlistIndex != null)
              ListTile(
                leading: const Icon(Icons.remove_circle_outline),
                title: const Text('Remove from this playlist'),
                onTap: () {
                  close();
                  Store.i.removeFromPlaylist(playlist, playlistIndex);
                  toast('Removed from ${playlist.name}');
                },
              ),
            ListTile(
              leading: const Icon(Icons.queue_play_next),
              title: const Text('Play next'),
              onTap: () {
                close();
                Player.i.playNext(t);
              },
            ),
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: const Text('Add to queue'),
              onTap: () {
                close();
                Player.i.addToQueue(t);
              },
            ),
            if (!t.remote) ...[
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Go to artist'),
                onTap: () {
                  close();
                  nav.push(MaterialPageRoute(builder: (_) => CollectionScreen.artist(t.artist)));
                },
              ),
              if (t.album.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.album_outlined),
                  title: const Text('Go to album'),
                  onTap: () {
                    close();
                    nav.push(MaterialPageRoute(builder: (_) => CollectionScreen.album(t.album)));
                  },
                ),
            ],
          ]),
        ),
      );
    },
  );
}

Future<void> showAddToPlaylist(BuildContext context, Track t) {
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
                Store.i.addToPlaylist(p, t);
                if (ctx.mounted) Navigator.pop(ctx);
                toast('Added to ${p.name}');
              },
            ),
            for (final p in Store.i.playlists)
              ListTile(
                leading: PlaylistArt(p),
                title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${p.trackIds.length} songs'),
                trailing: p.trackIds.contains(t.id) ? const Icon(Icons.check_circle, color: AppColors.green) : null,
                onTap: () {
                  final added = Store.i.addToPlaylist(p, t);
                  Navigator.pop(ctx);
                  toast(added ? 'Added to ${p.name}' : 'Already in ${p.name}');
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
