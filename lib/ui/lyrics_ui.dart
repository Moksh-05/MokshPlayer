import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/lyrics.dart';
import '../services/player.dart';
import 'theme.dart';

/// Full screen lyrics. Synced lyrics follow the song and you can tap a line
/// to jump there.
class LyricsScreen extends StatefulWidget {
  const LyricsScreen({super.key});
  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen> {
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  String? _trackId;
  Future<Lyrics?>? _future;
  int _active = -1;
  bool _userScrolling = false;

  void _ensureLoaded(Track t) {
    if (_trackId == t.id) return;
    _trackId = t.id;
    _active = -1;
    _keys.clear();
    _future = LyricsService.get(t);
  }

  void _follow(Lyrics l, Duration pos) {
    if (!l.synced) return;
    var idx = -1;
    for (var k = 0; k < l.lines.length; k++) {
      if (l.lines[k].at! <= pos + const Duration(milliseconds: 300)) idx = k;
    }
    if (idx == _active) return;
    _active = idx;
    if (_userScrolling || idx < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[idx]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Player.i,
      builder: (context, _) {
        final t = Player.i.current;
        if (t == null) return const Scaffold(body: Center(child: Text('Nothing playing')));
        _ensureLoaded(t);
        return Scaffold(
          backgroundColor: const Color(0xFF3B2E5A),
          appBar: AppBar(
            backgroundColor: const Color(0xFF3B2E5A),
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
              Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Colors.white70)),
            ]),
          ),
          body: FutureBuilder<Lyrics?>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: Colors.white));
              final l = snap.data;
              if (l == null || l.lines.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text("Couldn't find lyrics for this song.\nIf you're offline, they'll show next time you're online.",
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: Colors.white70)),
                  ),
                );
              }
              return NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n is ScrollStartNotification && n.dragDetails != null) _userScrolling = true;
                  if (n is ScrollEndNotification) {
                    Future.delayed(const Duration(seconds: 3), () => _userScrolling = false);
                  }
                  return false;
                },
                child: StreamBuilder<Duration>(
                  stream: Player.i.audio.positionStream,
                  builder: (context, p) {
                    _follow(l, p.data ?? Duration.zero);
                    return ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 200),
                      itemCount: l.lines.length + 1,
                      itemBuilder: (_, k) {
                        if (k == l.lines.length) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 24),
                            child: Text(l.synced ? l.source : '${l.source} (not synced)', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                          );
                        }
                        final line = l.lines[k];
                        final key = _keys.putIfAbsent(k, () => GlobalKey());
                        final past = l.synced && k < _active;
                        final now = l.synced && k == _active;
                        return GestureDetector(
                          key: key,
                          onTap: line.at == null ? null : () => Player.i.audio.seek(line.at),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: TextStyle(
                                fontSize: 24,
                                height: 1.3,
                                fontWeight: FontWeight.w800,
                                color: !l.synced ? Colors.white : now ? Colors.white : past ? Colors.white70 : Colors.black.withValues(alpha: 0.55),
                              ),
                              child: Text(line.text.isEmpty ? '♪' : line.text),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              );
            },
          ),
          bottomNavigationBar: Container(
            color: AppColors.bg,
            child: SafeArea(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(icon: const Icon(Icons.skip_previous), onPressed: Player.i.previous),
                StreamBuilder<bool>(
                  stream: Player.i.audio.playingStream,
                  builder: (_, s) => IconButton(
                    iconSize: 40,
                    icon: Icon((s.data ?? false) ? Icons.pause_circle_filled : Icons.play_circle_filled),
                    onPressed: Player.i.togglePlay,
                  ),
                ),
                IconButton(icon: const Icon(Icons.skip_next), onPressed: Player.i.next),
              ]),
            ),
          ),
        );
      },
    );
  }
}
