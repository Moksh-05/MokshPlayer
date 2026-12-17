import 'package:material_ui/material_ui.dart';

import '../models.dart';

import '../services/online.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'collection.dart';
import 'settings.dart';
import 'theme.dart';
import 'wrapped.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Good night';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_greeting()),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'Recently played',
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => CollectionScreen.custom('Recently played', Store.i.recentTracks))),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Store.i,
        builder: (context, _) {
          final s = Store.i;
          if (s.library.isEmpty && s.scanning) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s.library.isEmpty && s.recentTracks.isEmpty) {
            return const NoMusicState();
          }
          final quick = <Widget>[
            _QuickTile(
              leading: const LikedArt(size: 56),
              label: 'Liked Songs',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.liked())),
            ),
            for (final p in s.playlists.take(5))
              _QuickTile(
                leading: PlaylistArt(p, size: 56),
                label: p.name,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.playlist(p))),
              ),
          ];
          final recent = s.recentTracks;
          final most = s.mostPlayed;
          final artists = s.byArtist.entries.where((e) => e.key != 'Unknown artist').toList()
            ..sort((a, b) => b.value.length.compareTo(a.value.length));
          return RefreshIndicator(
            color: AppColors.green,
            onRefresh: () async {
              await Future.wait([s.rescan(), s.refreshSuggestions(force: true)]);
            },
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 3,
                    children: quick,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Material(
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: Ink(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0xFFAF2896), Color(0xFF509BF5)]),
                      ),
                      child: InkWell(
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WrappedScreen())),
                        child: const Padding(
                          padding: EdgeInsets.all(16),
                          child: Row(children: [
                            Icon(Icons.insights, size: 32),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Your Wrapped', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                                Text('Minutes listened, top songs and artists', style: TextStyle(color: Colors.white70)),
                              ]),
                            ),
                            Icon(Icons.chevron_right),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                if (recent.isNotEmpty) ...[
                  const SectionTitle('Recently played'),
                  Shelf(tracks: recent.take(15).toList(), onTap: (i) => Player.i.play(recent, index: i)),
                ],
                _MadeForYou(),
                if (most.length >= 3) ...[
                  const SectionTitle('Your top songs'),
                  Shelf(tracks: most, onTap: (i) => Player.i.play(most, index: i)),
                ],
                if (s.library.isNotEmpty) ...[
                  const SectionTitle('Recently added'),
                  Shelf(tracks: s.recentlyAdded, onTap: (i) => Player.i.play(s.recentlyAdded, index: i)),
                ],
                if (artists.isNotEmpty) ...[
                  const SectionTitle('Your artists'),
                  SizedBox(
                    height: 170,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: artists.length.clamp(0, 15),
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, i) {
                        final e = artists[i];
                        return GestureDetector(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.artist(e.key))),
                          child: SizedBox(
                            width: 120,
                            child: Column(children: [
                              ClipOval(child: Artwork(e.value.first.art, size: 120, radius: 0, icon: Icons.person)),
                              const SizedBox(height: 8),
                              Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MadeForYou extends StatefulWidget {
  @override
  State<_MadeForYou> createState() => _MadeForYouState();
}

class _MadeForYouState extends State<_MadeForYou> {
  @override
  void initState() {
    super.initState();
    // After the first frame, so we never notify listeners during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) => Store.i.refreshSuggestions());
  }

  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    final sug = s.suggestions;
    if (sug.isEmpty && !s.loadingSuggestions) {
      if (s.online) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 24, 16, 0),
        child: Row(children: [
          Icon(Icons.wifi_off, color: AppColors.muted, size: 18),
          SizedBox(width: 8),
          Expanded(child: Text('Offline. Suggestions show up when you are online. Your music still plays.', style: TextStyle(color: AppColors.muted))),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle('Made for you',
          action: s.loadingSuggestions
              ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(icon: const Icon(Icons.refresh), tooltip: 'New suggestions', onPressed: () => s.refreshSuggestions(force: true))),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Text('Based on the artists you listen to. Cloud icon = full free song, timer icon = 30s preview.',
            style: TextStyle(color: AppColors.muted, fontSize: 12)),
      ),
      if (sug.isNotEmpty) Shelf(tracks: sug, onTap: (i) => Player.i.play(sug, index: i)),
      // "More like <artist>" rows, one per artist from your library.
      for (final e in _bySeed(sug).entries.take(3)) ...[
        SectionTitle('More like ${e.key}'),
        Shelf(tracks: e.value, onTap: (i) => Player.i.play(e.value, index: i)),
      ],
    ]);
  }
}

Map<String, List<Track>> _bySeed(List<Track> sug) {
  final m = <String, List<Track>>{};
  for (final t in sug) {
    final seed = Online.seedOf[t.id];
    if (seed != null) m.putIfAbsent(seed, () => []).add(t);
  }
  m.removeWhere((_, v) => v.length < 3);
  return m;
}

class _QuickTile extends StatelessWidget {
  final Widget leading;
  final String label;
  final VoidCallback onTap;
  const _QuickTile({required this.leading, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(children: [
            leading,
            const SizedBox(width: 8),
            Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
          ]),
        ),
      );
}

/// Shown when no songs were found, with the exact fix for each cause.
class NoMusicState extends StatelessWidget {
  const NoMusicState({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.i;
    if (s.access == LibraryAccess.permanentlyDenied || s.access == LibraryAccess.denied) {
      return EmptyState(
        icon: Icons.lock_outline,
        title: 'Allow access to your music',
        body: 'Moksh Player needs the Music and audio permission to find songs on your phone.',
        action: PillButton(
          s.access == LibraryAccess.permanentlyDenied ? 'Open settings' : 'Allow access',
          onPressed: () async {
            if (s.access == LibraryAccess.permanentlyDenied) {
              await openAppSettingsSafe();
            } else if (await s.requestAccess()) {
              await s.rescan();
            }
          },
        ),
      );
    }
    return EmptyState(
      icon: Icons.library_music_outlined,
      title: 'No songs yet',
      body: 'Put songs in your Music or Download folder, or import them here. Then pull down to refresh.',
      action: Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
        PillButton('Import songs', icon: Icons.file_download_outlined, onPressed: () => importSongs(context)),
        PillButton('Refresh', filled: false, onPressed: s.rescan),
      ]),
    );
  }
}
