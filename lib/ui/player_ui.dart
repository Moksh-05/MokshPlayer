import 'dart:async';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'lyrics_ui.dart';
import 'theme.dart';
import 'widgets.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Player.i,
      builder: (context, _) {
        final t = Player.i.current;
        if (t == null) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => openNowPlaying(context),
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -200) openNowPlaying(context);
          },
          child: Container(
            margin: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(8)),
            clipBehavior: Clip.antiAlias,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 0, 6),
                child: Row(children: [
                  Hero(tag: 'art', child: Artwork(t.art, size: 42)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                    ]),
                  ),
                  LikeButton(t),
                  const PlayPauseButton(size: 30),
                ]),
              ),
              const _ThinProgress(),
            ]),
          ),
        );
      },
    );
  }
}

class _ThinProgress extends StatelessWidget {
  const _ThinProgress();
  @override
  Widget build(BuildContext context) {
    final a = Player.i.audio;
    return StreamBuilder<Duration>(
      stream: a.positionStream,
      builder: (_, snap) {
        final total = a.duration?.inMilliseconds ?? 0;
        final v = total > 0 ? (snap.data?.inMilliseconds ?? 0) / total : 0.0;
        return LinearProgressIndicator(
          value: v.clamp(0.0, 1.0),
          minHeight: 2,
          backgroundColor: Colors.white12,
          valueColor: const AlwaysStoppedAnimation(Colors.white),
        );
      },
    );
  }
}

class LikeButton extends StatelessWidget {
  final Track t;
  final double size;
  const LikeButton(this.t, {super.key, this.size = 24});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Store.i,
        builder: (_, _) {
          final liked = Store.i.isLiked(t.id);
          return IconButton(
            iconSize: size,
            tooltip: liked ? 'Remove from Liked Songs' : 'Add to Liked Songs',
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(liked ? Icons.favorite : Icons.favorite_border,
                  key: ValueKey(liked), color: liked ? AppColors.green : Colors.white),
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              Store.i.toggleLike(t);
            },
          );
        },
      );
}

class PlayPauseButton extends StatelessWidget {
  final double size;
  final bool big;
  const PlayPauseButton({super.key, this.size = 28, this.big = false});
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlayerState>(
      stream: Player.i.audio.playerStateStream,
      builder: (_, snap) {
        final st = snap.data;
        final playing = st?.playing ?? false;
        final loading = st?.processingState == ProcessingState.loading || st?.processingState == ProcessingState.buffering;
        final icon = Icon(playing ? Icons.pause : Icons.play_arrow, size: size, color: big ? Colors.black : Colors.white);
        Widget child = loading && playing
            ? SizedBox(width: size * 0.8, height: size * 0.8, child: CircularProgressIndicator(strokeWidth: 2.5, color: big ? Colors.black : Colors.white))
            : icon;
        if (big) {
          return SizedBox(
            width: 68,
            height: 68,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(),
              child: InkWell(customBorder: const CircleBorder(), onTap: Player.i.togglePlay, child: Center(child: child)),
            ),
          );
        }
        return IconButton(onPressed: Player.i.togglePlay, icon: child, tooltip: playing ? 'Pause' : 'Play');
      },
    );
  }
}

void openNowPlaying(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => const NowPlayingScreen(),
    transitionsBuilder: (_, anim, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ));
}

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Player.i,
      builder: (context, _) {
        final p = Player.i;
        final t = p.current;
        if (t == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && Navigator.canPop(context)) Navigator.pop(context);
          });
          return const Scaffold();
        }
        final w = MediaQuery.sizeOf(context).width;
        final artSize = (w - 48).clamp(200.0, MediaQuery.sizeOf(context).height * 0.42);
        return Scaffold(
          body: GestureDetector(
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) > 300) Navigator.pop(context);
            },
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF3A3A4A), AppColors.bg],
                  stops: [0, 0.75],
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(children: [
                    Row(children: [
                      IconButton(icon: const Icon(Icons.keyboard_arrow_down, size: 32), onPressed: () => Navigator.pop(context)),
                      Expanded(
                        child: Column(children: [
                          Text(t.remote ? (t.previewOnly ? 'PREVIEW FROM DEEZER' : 'STREAMING FROM AUDIUS') : 'PLAYING FROM YOUR LIBRARY',
                              style: const TextStyle(fontSize: 11, letterSpacing: 1, color: AppColors.muted)),
                          Text(t.album.isEmpty ? t.artist : t.album,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                      ),
                      IconButton(icon: const Icon(Icons.more_vert), onPressed: () => showTrackMenu(context, t)),
                    ]),
                    const Spacer(),
                    GestureDetector(
                      onHorizontalDragEnd: (d) {
                        final v = d.primaryVelocity ?? 0;
                        if (v < -300) p.next();
                        if (v > 300) p.previous();
                      },
                      child: Hero(tag: 'art', child: Artwork(t.art, size: artSize, radius: 8)),
                    ),
                    const Spacer(),
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, color: AppColors.muted)),
                        ]),
                      ),
                      LikeButton(t, size: 28),
                    ]),
                    const SizedBox(height: 8),
                    const SeekBar(),
                    const _Controls(),
                    const SizedBox(height: 8),
                    Row(children: [
                      _SleepButton(),
                      const Spacer(),
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                        icon: const Icon(Icons.lyrics_outlined),
                        label: const Text('Lyrics'),
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LyricsScreen())),
                      ),
                      IconButton(
                        icon: const Icon(Icons.queue_music),
                        tooltip: 'Queue',
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QueueScreen())),
                      ),
                    ]),
                    const SizedBox(height: 8),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();
  @override
  Widget build(BuildContext context) {
    final p = Player.i;
    final a = p.audio;
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      IconButton(
        iconSize: 26,
        tooltip: 'Shuffle',
        icon: Icon(Icons.shuffle, color: p.shuffle ? AppColors.green : Colors.white),
        onPressed: p.toggleShuffle,
      ),
      IconButton(iconSize: 40, tooltip: 'Previous', icon: const Icon(Icons.skip_previous), onPressed: p.previous),
      const PlayPauseButton(size: 38, big: true),
      IconButton(iconSize: 40, tooltip: 'Next', icon: const Icon(Icons.skip_next), onPressed: p.next),
      IconButton(
        iconSize: 26,
        tooltip: 'Repeat',
        icon: Icon(a.loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
            color: a.loopMode == LoopMode.off ? Colors.white : AppColors.green),
        onPressed: p.cycleRepeat,
      ),
    ]);
  }
}

/// Seek bar that does not jump back while you drag it.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key});
  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final a = Player.i.audio;
    return StreamBuilder<Duration>(
      stream: a.positionStream,
      builder: (_, snap) {
        final total = a.duration ?? Duration.zero;
        final pos = snap.data ?? Duration.zero;
        final maxMs = total.inMilliseconds.toDouble();
        final value = (_drag ?? pos.inMilliseconds.toDouble()).clamp(0.0, maxMs > 0 ? maxMs : 1.0);
        return Column(children: [
          Slider(
            min: 0,
            max: maxMs > 0 ? maxMs : 1,
            value: maxMs > 0 ? value : 0,
            onChanged: maxMs > 0 ? (v) => setState(() => _drag = v) : null,
            onChangeEnd: (v) async {
              await a.seek(Duration(milliseconds: v.round()));
              if (mounted) setState(() => _drag = null);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(fmtDuration(Duration(milliseconds: value.round())), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              Text(maxMs > 0 ? fmtDuration(total) : '--:--', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ]);
      },
    );
  }
}

class _SleepButton extends StatefulWidget {
  @override
  State<_SleepButton> createState() => _SleepButtonState();
}

class _SleepButtonState extends State<_SleepButton> {
  Timer? _tick;
  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Player.i;
    final on = p.sleepAt != null || p.sleepAfterSong;
    String? label;
    if (p.sleepAt != null) {
      final left = p.sleepAt!.difference(DateTime.now());
      label = '${left.inMinutes + 1} min';
    } else if (p.sleepAfterSong) {
      label = 'End of song';
    }
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: on ? AppColors.green : Colors.white),
      icon: const Icon(Icons.bedtime_outlined),
      label: Text(label ?? 'Sleep'),
      onPressed: () => showModalBottomSheet(
        context: context,
        useRootNavigator: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final m in [5, 15, 30, 45, 60])
              ListTile(
                title: Text('$m minutes'),
                onTap: () {
                  p.setSleepTimer(Duration(minutes: m));
                  Navigator.pop(ctx);
                  toast('Sleep timer set for $m minutes');
                },
              ),
            ListTile(
              title: const Text('End of this song'),
              onTap: () {
                p.setSleepTimer(null, endOfSong: true);
                Navigator.pop(ctx);
                toast('Will stop after this song');
              },
            ),
            if (on)
              ListTile(
                title: const Text('Turn off timer', style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  p.setSleepTimer(null);
                  Navigator.pop(ctx);
                },
              ),
          ]),
        ),
      ).then((_) {
        if (mounted) setState(() {});
      }),
    );
  }
}

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Player.i,
      builder: (context, _) {
        final p = Player.i;
        final t = p.current;
        final next = p.upNext;
        final base = p.currentIndex + 1;
        return Scaffold(
          appBar: AppBar(title: const Text('Queue')),
          body: CustomScrollView(slivers: [
            if (t != null) ...[
              const SliverToBoxAdapter(child: SectionTitle('Now playing')),
              SliverToBoxAdapter(
                child: ListTile(
                  leading: Artwork(t.art),
                  title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.green)),
                  subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: SectionTitle('Next up', action: Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('Autoplay', style: TextStyle(color: AppColors.muted)),
                Switch(value: p.autoplay, onChanged: p.setAutoplay),
              ])),
            ),
            if (next.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Nothing queued. With Autoplay on, similar songs keep playing.', style: TextStyle(color: AppColors.muted)),
                ),
              )
            else
              SliverReorderableList(
                itemCount: next.length,
                onReorderItem: (a, b) => p.moveInQueue(base + a, base + b),
                itemBuilder: (context, k) {
                  final (qi, tr) = next[k];
                  return Material(
                    key: ValueKey('q$qi-${tr.id}'),
                    color: AppColors.bg,
                    child: Dismissible(
                      key: ValueKey('d$qi-${tr.id}'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: Colors.redAccent,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(Icons.delete_outline),
                      ),
                      onDismissed: (_) => p.removeAt(qi),
                      child: ListTile(
                        onTap: () => p.jumpTo(qi),
                        leading: Artwork(tr.art),
                        title: Text(tr.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(tr.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: ReorderableDragStartListener(index: k, child: const Icon(Icons.drag_handle, color: AppColors.muted)),
                      ),
                    ),
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
      },
    );
  }
}
