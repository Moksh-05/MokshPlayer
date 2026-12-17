import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/online.dart';
import '../services/player.dart';
import '../services/store.dart';
import 'collection.dart';
import 'theme.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _q = '';
  List<Track> _local = [];
  List<Track> _audius = [];
  List<Track> _deezer = [];
  bool _loadingOnline = false;
  String? _onlineError;
  int _req = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    setState(() {
      _q = v;
      _local = Store.i.searchLibrary(v); // instant, offline
    });
    _debounce?.cancel();
    if (v.trim().length < 2) {
      setState(() {
        _audius = [];
        _deezer = [];
        _loadingOnline = false;
        _onlineError = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () => _searchOnline(v));
  }

  Future<void> _searchOnline(String q) async {
    final id = ++_req;
    setState(() {
      _loadingOnline = true;
      _onlineError = null;
    });
    try {
      final results = await Future.wait([
        Online.searchAudius(q).catchError((_) => <Track>[]),
        Online.searchDeezer(q).catchError((_) => <Track>[]),
      ]);
      if (!mounted || id != _req) return; // a newer search started
      setState(() {
        _audius = results[0];
        _deezer = results[1];
        if (_audius.isEmpty && _deezer.isEmpty) _onlineError = 'offline';
      });
    } finally {
      if (mounted && id == _req) setState(() => _loadingOnline = false);
    }
  }

  void _submit(String v) {
    Store.i.addRecentSearch(v);
    _focus.unfocus();
  }

  void _setQuery(String q) {
    _ctrl.text = q;
    _ctrl.selection = TextSelection.collapsed(offset: q.length);
    _onChanged(q);
    _submit(q);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _ctrl,
            focusNode: _focus,
            onChanged: _onChanged,
            onSubmitted: _submit,
            textInputAction: TextInputAction.search,
            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w500),
            cursorColor: Colors.black,
            decoration: InputDecoration(
              hintText: 'What do you want to listen to?',
              prefixIcon: const Icon(Icons.search, color: Colors.black87),
              suffixIcon: _q.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.close, color: Colors.black87), onPressed: () => _setQueryClear()),
            ),
          ),
        ),
        Expanded(child: _q.trim().isEmpty ? _idle() : _results()),
      ]),
    );
  }

  void _setQueryClear() {
    _ctrl.clear();
    _onChanged('');
    _focus.requestFocus();
  }

  Widget _idle() {
    return ListenableBuilder(
      listenable: Store.i,
      builder: (context, _) {
        final s = Store.i;
        final artists = s.byArtist.keys.where((a) => a != 'Unknown artist').take(12).toList();
        return ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
          if (s.recentSearches.isNotEmpty) ...[
            SectionTitle('Recent searches', action: TextButton(onPressed: s.clearRecentSearches, child: const Text('Clear'))),
            for (final r in s.recentSearches)
              ListTile(leading: const Icon(Icons.history, color: AppColors.muted), title: Text(r), onTap: () => _setQuery(r)),
          ],
          if (artists.isNotEmpty) ...[
            const SectionTitle('Browse your artists'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.7,
                children: [
                  for (var k = 0; k < artists.length; k++)
                    _GenreCard(
                      label: artists[k],
                      color: Colors.primaries[(artists[k].hashCode & 0x7fffffff) % Colors.primaries.length].shade700,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.artist(artists[k]))),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
        ]);
      },
    );
  }

  Widget _results() {
    final artists = <String>{for (final t in _local) t.artist}.take(5).toList();
    return ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
      if (_local.isNotEmpty) ...[
        const SectionTitle('In your library'),
        for (final a in artists)
          if (normalize(a).contains(normalize(_q)))
            ListTile(
              leading: ClipOval(child: Artwork(_local.firstWhere((t) => t.artist == a).art, icon: Icons.person, radius: 0)),
              title: Text(a),
              subtitle: const Text('Artist'),
              onTap: () {
                Store.i.addRecentSearch(_q);
                Navigator.push(context, MaterialPageRoute(builder: (_) => CollectionScreen.artist(a)));
              },
            ),
        for (var k = 0; k < _local.length && k < 30; k++)
          TrackTile(_local[k], onTap: () {
            Store.i.addRecentSearch(_q);
            Player.i.play(_local, index: k);
          }),
      ] else
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('No songs in your library match "$_q".', style: const TextStyle(color: AppColors.muted)),
        ),
      if (_loadingOnline) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      if (!_loadingOnline && _onlineError != null)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Online results need internet (or nothing matched online).', style: TextStyle(color: AppColors.muted)),
        ),
      if (_audius.isNotEmpty) ...[
        const SectionTitle('Free full songs (Audius)'),
        for (var k = 0; k < _audius.length; k++)
          TrackTile(_audius[k], onTap: () {
            Store.i.addRecentSearch(_q);
            Player.i.play(_audius, index: k);
          }),
      ],
      if (_deezer.isNotEmpty) ...[
        const SectionTitle('Previews (Deezer, 30s)'),
        for (var k = 0; k < _deezer.length; k++)
          TrackTile(_deezer[k], onTap: () {
            Store.i.addRecentSearch(_q);
            Player.i.play(_deezer, index: k);
          }),
      ],
      const SizedBox(height: 24),
    ]);
  }
}

class _GenreCard extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _GenreCard({required this.label, required this.color, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: Alignment.topLeft,
              child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      );
}
