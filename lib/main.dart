import 'dart:async';

import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'services/audio_handler.dart';
import 'services/player.dart';
import 'services/stats.dart';
import 'services/store.dart';
import 'services/updater.dart';
import 'ui/home.dart';
import 'ui/library.dart';
import 'ui/player_ui.dart';
import 'ui/search.dart';
import 'ui/settings.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

final rootNavKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Stats.i.init();
  await Store.i.init();
  await Player.i.init();
  try {
    await AudioService.init(
      builder: MokshAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'app.moksh.player.audio',
        androidNotificationChannelName: 'Music playback',
        // Stay a foreground service while paused, so Android does not kill
        // the player and play from the lock screen keeps working.
        androidStopForegroundOnPause: false,
        androidNotificationIcon: 'drawable/ic_stat_music',
      ),
    );
  } catch (e) {
    debugPrint('audio service init failed: $e');
  }
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.black,
  ));
  runApp(const MokshApp());
}

class MokshApp extends StatelessWidget {
  const MokshApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Moksh Player',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        darkTheme: buildTheme(),
        themeMode: ThemeMode.dark,
        navigatorKey: rootNavKey,
        scaffoldMessengerKey: messengerKey,
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  final _navKeys = List.generate(3, (_) => GlobalKey<NavigatorState>());
  StreamSubscription<String>? _msgSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _msgSub = Player.i.messages.listen(toast);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startup());
  }

  Future<void> _startup() async {
    final s = Store.i;
    if (await s.requestAccess()) {
      await s.rescan(silent: s.library.isNotEmpty);
    }
    unawaited(s.refreshSuggestions());
    unawaited(_quietUpdateCheck());
  }

  Future<void> _quietUpdateCheck() async {
    try {
      final u = await Updater.check();
      if (u == null) return;
      messengerKey.currentState?.showSnackBar(SnackBar(
        content: Text('Update ${u.version} is available'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'UPDATE',
          textColor: Colors.green.shade800,
          onPressed: () => _navKeys[_tab].currentState?.push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
      ));
    } catch (_) {
      // Silent: the Settings button shows errors when the user asks.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Store.i.syncIfStale(); // picks up songs downloaded while away
      Store.i.refreshSuggestions();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      Store.i.saveNow();
      Player.i.persist();
      Player.i.checkpoint(); // keeps Wrapped minutes even if the app is closed
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _msgSub?.cancel();
    super.dispose();
  }

  void _selectTab(int i) {
    if (i == _tab) {
      // Tapping the current tab again goes back to its first screen.
      _navKeys[i].currentState?.popUntil((r) => r.isFirst);
    } else {
      setState(() => _tab = i);
    }
  }

  Widget _tabNav(int i, Widget root) => Offstage(
        offstage: _tab != i,
        child: TickerMode(
          enabled: _tab == i,
          child: HeroControllerScope.none(
            child: Navigator(
              key: _navKeys[i],
              onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => root),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = _navKeys[_tab].currentState;
        if (nav != null && await nav.maybePop()) return;
        if (_tab != 0) {
          setState(() => _tab = 0);
          return;
        }
        // Like Spotify: back on Home sends the app to the background, music keeps playing.
        await SystemNavigator.pop();
      },
      child: Scaffold(
        body: Stack(children: [
          _tabNav(0, const HomeScreen()),
          _tabNav(1, const SearchScreen()),
          _tabNav(2, const LibraryScreen()),
        ]),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _selectTab,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_filled), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.search), selectedIcon: Icon(Icons.manage_search), label: 'Search'),
              NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music), label: 'Your Library'),
            ],
          ),
        ]),
      ),
    );
  }
}
