import 'package:material_ui/material_ui.dart';

import '../services/stats.dart';
import 'theme.dart';
import 'widgets.dart';

enum WrappedRange { month, year, days30, all }

/// Spotify Wrapped style stats, worked out on the phone.
class WrappedScreen extends StatefulWidget {
  const WrappedScreen({super.key});
  @override
  State<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends State<WrappedScreen> {
  WrappedRange range = WrappedRange.year;
  Future<WrappedData>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime, DateTime) _span() {
    final now = DateTime.now();
    final end = now.add(const Duration(days: 1));
    return switch (range) {
      WrappedRange.month => (DateTime(now.year, now.month), end),
      WrappedRange.year => (DateTime(now.year), end),
      WrappedRange.days30 => (now.subtract(const Duration(days: 30)), end),
      WrappedRange.all => (DateTime(2000), end),
    };
  }

  void _load() {
    final (a, b) = _span();
    setState(() => _future = Stats.i.fetch(a, b));
  }

  String _label(WrappedRange r) => switch (r) {
        WrappedRange.month => 'This month',
        WrappedRange.year => '${DateTime.now().year}',
        WrappedRange.days30 => 'Last 30 days',
        WrappedRange.all => 'All time',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your Wrapped')),
      body: Column(children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            children: [
              for (final r in WrappedRange.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_label(r)),
                    selected: range == r,
                    showCheckmark: false,
                    labelStyle: TextStyle(color: range == r ? Colors.black : Colors.white, fontWeight: FontWeight.w600),
                    onSelected: (_) {
                      range = r;
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<WrappedData>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (snap.hasError) {
                return EmptyState(
                  icon: Icons.error_outline,
                  title: 'Could not read your stats',
                  body: snap.error.toString(),
                  action: PillButton('Try again', onPressed: _load),
                );
              }
              final d = snap.data!;
              if (d.totalMs == 0) {
                return const EmptyState(
                  icon: Icons.insights,
                  title: 'No listening yet',
                  body: 'Play some music. Every song you listen to for 5 seconds or more counts.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _load(),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  _BigCard(
                    colors: const [Color(0xFF1ED760), Color(0xFF0D7A3A)],
                    top: 'You listened for',
                    big: '${_fmt(d.minutes)} minutes',
                    bottom: '${d.plays} plays · ${d.songs} songs · ${d.artists} artists · ${d.days} days',
                  ),
                  if (d.topArtists.isNotEmpty)
                    _BigCard(
                      colors: const [Color(0xFFAF2896), Color(0xFF509BF5)],
                      top: 'Your top artist',
                      big: d.topArtists.first.title,
                      bottom: '${_fmt(d.topArtists.first.ms ~/ 60000)} minutes together',
                    ),
                  if (d.topSongs.isNotEmpty)
                    _BigCard(
                      colors: const [Color(0xFFF59B23), Color(0xFFE8115B)],
                      top: 'Your top song',
                      big: d.topSongs.first.title,
                      bottom: '${d.topSongs.first.subtitle} · played ${d.topSongs.first.count} times',
                    ),
                  const SectionTitle('Top songs'),
                  for (var k = 0; k < d.topSongs.length; k++) _rank(k, d.topSongs[k].title, '${d.topSongs[k].subtitle} · ${_fmt(d.topSongs[k].ms ~/ 60000)} min'),
                  const SectionTitle('Top artists'),
                  for (var k = 0; k < d.topArtists.length; k++)
                    _rank(k, d.topArtists[k].title, '${_fmt(d.topArtists[k].ms ~/ 60000)} min · ${d.topArtists[k].count} songs'),
                  if (d.topAlbums.isNotEmpty) ...[
                    const SectionTitle('Top albums'),
                    for (var k = 0; k < d.topAlbums.length; k++)
                      _rank(k, d.topAlbums[k].title, '${d.topAlbums[k].subtitle} · ${_fmt(d.topAlbums[k].ms ~/ 60000)} min'),
                  ],
                  const SectionTitle('When you listen'),
                  _HourChart(d.byHour),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }

  static String _fmt(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var k = 0; k < s.length; k++) {
      if (k > 0 && (s.length - k) % 3 == 0) b.write(',');
      b.write(s[k]);
    }
    return b.toString();
  }

  Widget _rank(int k, String title, String sub) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SizedBox(
          width: 32,
          child: Text('${k + 1}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.muted)),
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}

class _BigCard extends StatelessWidget {
  final List<Color> colors;
  final String top, big, bottom;
  const _BigCard({required this.colors, required this.top, required this.big, required this.bottom});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(top, style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white70)),
          const SizedBox(height: 6),
          Text(big, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, height: 1.1)),
          const SizedBox(height: 8),
          Text(bottom, style: const TextStyle(color: Colors.white)),
        ]),
      );
}

class _HourChart extends StatelessWidget {
  final Map<int, int> byHour;
  const _HourChart(this.byHour);
  @override
  Widget build(BuildContext context) {
    final maxV = byHour.values.fold<int>(1, (a, b) => b > a ? b : a);
    var peak = 0;
    byHour.forEach((h, v) {
      if (v == maxV) peak = h;
    });
    String hh(int h) => h == 0 ? '12 AM' : h < 12 ? '$h AM' : h == 12 ? '12 PM' : '${h - 12} PM';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('You listen most around ${hh(peak)}', style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 12),
      SizedBox(
        height: 100,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var h = 0; h < 24; h++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Container(
                  height: 4 + 96 * (byHour[h] ?? 0) / maxV,
                  decoration: BoxDecoration(
                    color: h == peak ? AppColors.green : Colors.white24,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('12 AM', style: TextStyle(fontSize: 11, color: AppColors.muted)),
        Text('12 PM', style: TextStyle(fontSize: 11, color: AppColors.muted)),
        Text('11 PM', style: TextStyle(fontSize: 11, color: AppColors.muted)),
      ]),
    ]);
  }
}
