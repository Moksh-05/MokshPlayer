import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/stats.dart';
import 'theme.dart';
import 'widgets.dart';

enum WrappedRange { month, year, days30, all }

/// Listening stats, worked out on the phone.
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
      appBar: AppBar(title: const Text('Stats')),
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
                  icon: Icons.bar_chart_rounded,
                  title: 'No listening yet',
                  body: 'Play some music. Every song you listen to for 5 seconds or more counts.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _load(),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  PlayStoryCard(
                    label: _label(range),
                    onTap: () => Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
                      opaque: true,
                      pageBuilder: (_, _, _) => StoryScreen(data: d, label: _label(range)),
                      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
                    )),
                  ),
                  const SizedBox(height: 12),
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


String fmtNum(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var k = 0; k < s.length; k++) {
    if (k > 0 && (s.length - k) % 3 == 0) b.write(',');
    b.write(s[k]);
  }
  return b.toString();
}

/// Bold colour shapes behind the stats banner and story slides.
class _Blobs extends CustomPainter {
  final List<Color> colors;
  final int seed;
  final double t; // 0..1, slowly moves the shapes
  _Blobs(this.colors, {this.seed = 1, this.t = 0});

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(seed);
    for (var k = 0; k < colors.length; k++) {
      final paint = Paint()..color = colors[k];
      final cx = size.width * (r.nextDouble() * 1.2 - 0.1) + math.sin((t + k / 3) * math.pi * 2) * 12;
      final cy = size.height * (r.nextDouble() * 1.2 - 0.1) + math.cos((t + k / 4) * math.pi * 2) * 12;
      final rad = size.shortestSide * (0.35 + r.nextDouble() * 0.45);
      if (k.isEven) {
        canvas.drawCircle(Offset(cx, cy), rad, paint);
      } else {
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(r.nextDouble() * math.pi);
        canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: rad * 1.8, height: rad * 0.7), Radius.circular(rad)), paint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_Blobs old) => old.t != t || old.seed != seed || old.colors != colors;
}

/// Home screen banner for stats, in the style of a year in review poster.
class StatsBanner extends StatelessWidget {
  final VoidCallback onTap;
  const StatsBanner({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    return Material(
      color: const Color(0xFF2D1B69),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 150),
          child: Stack(children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _Blobs(const [Color(0xFFCDF564), Color(0xFFFF4632), Color(0xFFF573A0)], seed: year),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [const Color(0xFF2D1B69), const Color(0xFF2D1B69).withValues(alpha: 0.75), Colors.transparent],
                    stops: const [0, 0.55, 1],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('YOUR $year', style: const TextStyle(fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w800, color: Color(0xFFCDF564))),
                const SizedBox(height: 2),
                const Text('Stats', style: TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.5)),
                const SizedBox(height: 4),
                const Text('Top songs, artists and minutes', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                  child: const Text('See your stats', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class PlayStoryCard extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const PlayStoryCard({super.key, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF1A1A2E),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 110),
            child: Stack(children: [
              Positioned.fill(child: CustomPaint(painter: _Blobs(const [Color(0xFF1ED760), Color(0xFF509BF5), Color(0xFFF59B23)], seed: 7))),
              Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: 0.35))),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(label.toUpperCase(), style: const TextStyle(fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w800)),
                      const Text('Play your story', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1.1)),
                    ]),
                  ),
                  Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 34),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
}

class _Slide {
  final Color bg;
  final List<Color> shapes;
  final Color accent;
  final Widget Function(Color accent) build;
  const _Slide(this.bg, this.shapes, this.accent, this.build);
}

/// Full screen stats story. Tap right for next, left for back, hold to pause.
class StoryScreen extends StatefulWidget {
  final WrappedData data;
  final String label;
  const StoryScreen({super.key, required this.data, required this.label});
  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen> with TickerProviderStateMixin {
  late final List<_Slide> slides = _buildSlides();
  late final AnimationController progress = AnimationController(vsync: this, duration: const Duration(seconds: 7))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _go(1);
    })
    ..forward();
  late final AnimationController drift = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
  int page = 0;

  @override
  void dispose() {
    progress.dispose();
    drift.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final n = page + delta;
    if (n >= slides.length) {
      Navigator.pop(context);
      return;
    }
    setState(() => page = n.clamp(0, slides.length - 1));
    progress.forward(from: 0);
  }

  static Text _small(String s, [Color c = Colors.white]) =>
      Text(s, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c, height: 1.2));
  static Text _huge(String s, [Color c = Colors.white, double size = 56]) => Text(s,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w900, color: c, height: 0.95, letterSpacing: -2));

  Widget _list(String title, List<WrappedItem> items, Color accent, {bool showSub = true}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _huge(title, Colors.white, 40),
          const SizedBox(height: 28),
          for (var k = 0; k < math.min(5, items.length); k++)
            _Rise(
              delay: 150 * k,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Row(children: [
                  SizedBox(
                    width: 44,
                    child: Text('${k + 1}', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: accent)),
                  ),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(items[k].title,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                      if (showSub && items[k].subtitle.isNotEmpty)
                        Text(items[k].subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
                    ]),
                  ),
                ]),
              ),
            ),
        ],
      );

  List<_Slide> _buildSlides() {
    final d = widget.data;
    final hours = d.minutes / 60;
    var peak = 0, maxV = -1;
    d.byHour.forEach((h, v) {
      if (v > maxV) {
        maxV = v;
        peak = h;
      }
    });
    final (who, why) = switch (peak) {
      >= 5 && < 12 => ('Morning person', 'Your music peaks before noon.'),
      >= 12 && < 17 => ('Afternoon listener', 'Your music peaks after lunch.'),
      >= 17 && < 22 => ('Evening listener', 'Your music peaks after sunset.'),
      _ => ('Night owl', 'Your music peaks late at night.'),
    };
    String hh(int h) => h == 0 ? '12 AM' : h < 12 ? '$h AM' : h == 12 ? '12 PM' : '${h - 12} PM';
    return [
      _Slide(const Color(0xFF2D1B69), const [Color(0xFFCDF564), Color(0xFFFF4632), Color(0xFFF573A0)], const Color(0xFFCDF564),
          (a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                _small(widget.label.toUpperCase(), a),
                const SizedBox(height: 12),
                _huge('Your music, in numbers.'),
              ])),
      _Slide(const Color(0xFF0D7A3A), const [Color(0xFF1ED760), Color(0xFF0B4F26), Color(0xFFCDF564)], const Color(0xFFCDF564),
          (a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                _small('You listened for'),
                const SizedBox(height: 8),
                _CountUp(to: d.minutes, style: TextStyle(fontSize: 84, fontWeight: FontWeight.w900, color: a, height: 1, letterSpacing: -3)),
                _huge('minutes', Colors.white, 44),
                const SizedBox(height: 20),
                _small(hours >= 1 ? 'That is about ${hours.toStringAsFixed(hours < 10 ? 1 : 0)} hours, over ${d.days} days.' : 'Over ${d.days} days.',
                    Colors.white70),
              ])),
      if (d.topArtists.isNotEmpty)
        _Slide(const Color(0xFFAF2896), const [Color(0xFF509BF5), Color(0xFFF573A0), Color(0xFF7B2CBF)], const Color(0xFFFFE66D),
            (a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  _small('Your top artist was'),
                  const SizedBox(height: 12),
                  _Rise(child: _huge(d.topArtists.first.title, a)),
                  const SizedBox(height: 20),
                  _small('${fmtNum(d.topArtists.first.ms ~/ 60000)} minutes together.', Colors.white70),
                ])),
      if (d.topArtists.length > 1)
        _Slide(const Color(0xFF1E3264), const [Color(0xFF509BF5), Color(0xFF27856A), Color(0xFF8D67AB)], const Color(0xFF9BF0E1),
            (a) => _list('Your top artists', d.topArtists, a, showSub: false)),
      if (d.topSongs.isNotEmpty)
        _Slide(const Color(0xFFE8115B), const [Color(0xFFF59B23), Color(0xFFFF4632), Color(0xFFFFC864)], const Color(0xFF2D1B69),
            (a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  _small('Your top song was'),
                  const SizedBox(height: 12),
                  _Rise(child: _huge(d.topSongs.first.title, Colors.white)),
                  const SizedBox(height: 8),
                  _small(d.topSongs.first.subtitle, a),
                  const SizedBox(height: 20),
                  _small('You played it ${d.topSongs.first.count} times.', Colors.white),
                ])),
      if (d.topSongs.length > 1)
        _Slide(const Color(0xFF121212), const [Color(0xFF1ED760), Color(0xFF2D46B9), Color(0xFFE8115B)], const Color(0xFF1ED760),
            (a) => _list('Your top songs', d.topSongs, a)),
      _Slide(const Color(0xFF1A1A40), const [Color(0xFF3D2C8D), Color(0xFF916BBF), Color(0xFFC996CC)], const Color(0xFFFFC864),
          (a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                _small('You are a'),
                const SizedBox(height: 12),
                _Rise(child: _huge(who, a)),
                const SizedBox(height: 20),
                _small('$why Most of all around ${hh(peak)}.', Colors.white70),
              ])),
      _Slide(const Color(0xFF2D1B69), const [Color(0xFFCDF564), Color(0xFFFF4632), Color(0xFFF573A0)], const Color(0xFFCDF564),
          (a) => _Summary(d: d, label: widget.label, accent: a)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = slides[page];
    return Scaffold(
      backgroundColor: s.bg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (e) => _go(e.globalPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1),
        onLongPressStart: (_) => progress.stop(),
        onLongPressEnd: (_) => progress.forward(),
        child: Stack(children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: drift,
              builder: (_, _) => Opacity(
                opacity: 0.55,
                child: CustomPaint(painter: _Blobs(s.shapes.map((c) => c.withValues(alpha: 0.9)).toList(), seed: page * 13 + 3, t: drift.value)),
              ),
            ),
          ),
          SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: Row(children: [
                  for (var k = 0; k < slides.length; k++)
                    Expanded(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(2)),
                        alignment: Alignment.centerLeft,
                        child: k < page
                            ? Container(color: Colors.white)
                            : k == page
                                ? AnimatedBuilder(
                                    animation: progress,
                                    builder: (_, _) => FractionallySizedBox(widthFactor: progress.value, child: Container(color: Colors.white)),
                                  )
                                : null,
                      ),
                    ),
                ]),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 48),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: child),
                    ),
                    child: SizedBox.expand(key: ValueKey(page), child: s.build(s.accent)),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final WrappedData d;
  final String label;
  final Color accent;
  const _Summary({required this.d, required this.label, required this.accent});

  Widget _col(String title, List<WrappedItem> items) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (var k = 0; k < math.min(5, items.length); k++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('${k + 1}  ${items[k].title}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(label.toUpperCase(), style: TextStyle(color: accent, fontWeight: FontWeight.w800, letterSpacing: 2)),
        const SizedBox(height: 8),
        const Text('Your stats', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: -1.5, height: 1)),
        const SizedBox(height: 28),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _col('Top artists', d.topArtists),
          const SizedBox(width: 16),
          _col('Top songs', d.topSongs),
        ]),
        const SizedBox(height: 24),
        const Text('Minutes listened', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
        Text(fmtNum(d.minutes), style: TextStyle(fontSize: 48, fontWeight: FontWeight.w900, color: accent, height: 1.1)),
        Text('${fmtNum(d.plays)} plays · ${fmtNum(d.songs)} songs · ${fmtNum(d.artists)} artists',
            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
      ]);
}

/// Slides and fades its child up into place.
class _Rise extends StatelessWidget {
  final Widget child;
  final int delay;
  const _Rise({required this.child, this.delay = 0});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 500 + delay),
        curve: Interval(delay / (500 + delay), 1, curve: Curves.easeOutCubic),
        builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: c)),
        child: child,
      );
}

/// A number that counts up when it appears.
class _CountUp extends StatelessWidget {
  final int to;
  final TextStyle style;
  const _CountUp({required this.to, required this.style});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: to.toDouble()),
        duration: const Duration(milliseconds: 1400),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(fmtNum(v.round()), style: style)),
      );
}
