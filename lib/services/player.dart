import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'online.dart';
import 'stats.dart';
import 'store.dart';

/// Builds a shuffled order: [first] stays first, the rest is random.
List<Track> shuffledOrder(List<Track> tracks, Track first) {
  final rest = [...tracks]..remove(first);
  rest.shuffle();
  return [first, ...rest];
}

/// Spotify style player. The queue order is managed here (including
/// shuffle), so what you see in the queue is exactly what plays next.
class Player extends ChangeNotifier {
  Player._();
  static final Player i = Player._();

  final AudioPlayer audio = AudioPlayer(
    handleInterruptions: true,
    androidApplyAudioAttributes: true,
    handleAudioSessionActivation: true,
  );

  final List<Track> _queue = []; // play order
  List<Track> _original = []; // order before shuffle, to restore it
  bool shuffle = false;

  List<Track> get queue => List.unmodifiable(_queue);

  bool autoplay = true;
  Timer? _sleepTimer;
  DateTime? sleepAt;
  bool sleepAfterSong = false;
  final _messages = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;
  String? _lastRecordedId;
  int? _lastIndex;
  int _consecutiveErrors = 0;
  late File _stateFile;
  Timer? _persistTimer;
  int _playToken = 0;

  // Listening time for Wrapped.
  Track? _sessionTrack;
  DateTime? _sessionStart;
  final Stopwatch _listened = Stopwatch();

  Track? get current {
    final idx = audio.currentIndex;
    if (idx == null || idx < 0 || idx >= _queue.length) return null;
    return _queue[idx];
  }

  int get currentIndex => audio.currentIndex ?? 0;

  List<(int, Track)> get upNext {
    final idx = audio.currentIndex;
    if (idx == null || _queue.isEmpty) return [];
    return [for (var k = idx + 1; k < _queue.length; k++) (k, _queue[k])];
  }

  Future<void> init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    final dir = await getApplicationSupportDirectory();
    _stateFile = File('${dir.path}/player.json');

    audio.currentIndexStream.listen(_onIndex);
    audio.playingStream.listen((playing) {
      if (playing) {
        _listened.start();
      } else {
        _listened.stop();
      }
    });
    audio.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) _onQueueEnd();
      _schedulePersist();
      notifyListeners();
    });
    audio.errorStream.listen(_onError);
    await _restore();
  }

  MediaItem _media(Track t) => MediaItem(
        id: t.id,
        title: t.title,
        artist: t.artist,
        album: t.album.isEmpty ? null : t.album,
        duration: t.durationMs > 0 ? Duration(milliseconds: t.durationMs) : null,
        artUri: t.art == null ? null : (t.art!.startsWith('http') ? Uri.parse(t.art!) : Uri.file(t.art!)),
      );

  AudioSource _source(Track t) => AudioSource.uri(t.remote ? Uri.parse(t.uri) : Uri.file(t.uri), tag: _media(t));

  /// Plays [tracks] starting at [index]. Quick repeated taps are safe.
  /// [shuffleAll] starts a random song with shuffle on.
  Future<void> play(List<Track> tracks, {int index = 0, bool shuffleAll = false}) async {
    if (tracks.isEmpty) return;
    final token = ++_playToken;
    try {
      final usable = tracks.where((t) => t.remote || File(t.uri).existsSync()).toList();
      if (usable.isEmpty) {
        _messages.add('That song is no longer on your phone. Pull down on Library to refresh.');
        return;
      }
      var start = tracks[index.clamp(0, tracks.length - 1)];
      if (!usable.contains(start)) start = usable.first;
      if (shuffleAll) {
        start = usable[DateTime.now().microsecond % usable.length];
        shuffle = true;
      }
      _original = usable;
      final order = shuffle ? shuffledOrder(usable, start) : usable;
      _queue
        ..clear()
        ..addAll(order);
      _consecutiveErrors = 0;
      _endSession();
      await audio.setAudioSources(order.map(_source).toList(), initialIndex: order.indexOf(start), preload: false);
      if (token != _playToken) return;
      unawaited(audio.play());
    } on PlayerInterruptedException {
      // A newer tap replaced this one.
    } catch (e) {
      if (token == _playToken) _messages.add('Could not play this song.');
      debugPrint('play failed: $e');
    } finally {
      notifyListeners();
    }
  }

  Future<void> playNext(Track t) async {
    if (_queue.isEmpty) return play([t]);
    final idx = currentIndex + 1;
    _queue.insert(idx, t);
    _original.add(t);
    await audio.insertAudioSource(idx, _source(t));
    _messages.add('Playing next: ${t.title}');
    notifyListeners();
  }

  Future<void> addToQueue(Track t) => addAllToQueue([t]);

  Future<void> addAllToQueue(List<Track> ts) async {
    if (ts.isEmpty) return;
    if (_queue.isEmpty) return play(ts);
    _queue.addAll(ts);
    _original.addAll(ts);
    await audio.addAudioSources(ts.map(_source).toList());
    _messages.add(ts.length == 1 ? 'Added to queue' : 'Added ${ts.length} songs to queue');
    notifyListeners();
  }

  Future<void> removeAt(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queue.length || queueIndex == audio.currentIndex) return;
    _original.remove(_queue.removeAt(queueIndex));
    await audio.removeAudioSourceAt(queueIndex);
    notifyListeners();
  }

  Future<void> moveInQueue(int from, int to) async {
    if (from == to || from < 0 || to < 0 || from >= _queue.length || to >= _queue.length) return;
    final t = _queue.removeAt(from);
    _queue.insert(to, t);
    await audio.moveAudioSource(from, to);
    notifyListeners();
  }

  Future<void> jumpTo(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queue.length) return;
    await audio.seek(Duration.zero, index: queueIndex);
    unawaited(audio.play());
  }

  Future<void> togglePlay() async {
    if (_queue.isEmpty) return;
    if (audio.playing) {
      await audio.pause();
    } else {
      if (audio.processingState == ProcessingState.completed) {
        await audio.seek(Duration.zero, index: 0);
      }
      unawaited(audio.play());
    }
  }

  /// Previous restarts the song if more than 3 seconds in, like Spotify.
  Future<void> previous() async {
    if (audio.position > const Duration(seconds: 3) || !audio.hasPrevious) {
      await audio.seek(Duration.zero);
    } else {
      await audio.seekToPrevious();
    }
  }

  Future<void> next() async {
    if (audio.hasNext) {
      await audio.seekToNext();
    } else {
      await _onQueueEnd(force: true);
    }
  }

  /// Shuffle on: the songs after the current one are mixed. Shuffle off:
  /// the original order comes back, continuing from the current song.
  /// The song that is playing never stops or restarts.
  Future<void> toggleShuffle() async {
    final cur = current;
    shuffle = !shuffle;
    notifyListeners();
    if (cur == null || _queue.length < 2) return;
    final idx = currentIndex;
    final List<Track> after;
    if (shuffle) {
      _original = [..._queue];
      after = [..._queue.sublist(idx + 1), ..._queue.sublist(0, idx)]..shuffle();
    } else {
      final pos = _original.indexOf(cur);
      after = pos < 0 ? _queue.sublist(idx + 1) : _original.sublist(pos + 1);
    }
    try {
      // Drop everything except the current song, then add the new order.
      if (idx + 1 < _queue.length) await audio.removeAudioSourceRange(idx + 1, _queue.length);
      if (idx > 0) await audio.removeAudioSourceRange(0, idx);
      _queue
        ..clear()
        ..add(cur)
        ..addAll(after);
      if (after.isNotEmpty) await audio.addAudioSources(after.map(_source).toList());
      _messages.add(shuffle ? 'Shuffle on' : 'Shuffle off');
    } catch (e) {
      debugPrint('shuffle failed: $e');
    }
    _schedulePersist();
    notifyListeners();
  }

  Future<void> cycleRepeat() async {
    const order = [LoopMode.off, LoopMode.all, LoopMode.one];
    final next = order[(order.indexOf(audio.loopMode) + 1) % order.length];
    await audio.setLoopMode(next);
    _messages.add(switch (next) {
      LoopMode.off => 'Repeat off',
      LoopMode.all => 'Repeating queue',
      LoopMode.one => 'Repeating this song',
    });
    notifyListeners();
  }

  /// Sleep timer. The volume fades out over the last 10 seconds, then pauses.
  void setSleepTimer(Duration? d, {bool endOfSong = false}) {
    _sleepTimer?.cancel();
    sleepAt = null;
    sleepAfterSong = endOfSong;
    audio.setVolume(1);
    if (d != null) {
      sleepAt = DateTime.now().add(d);
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        final left = sleepAt!.difference(DateTime.now());
        if (left <= Duration.zero) {
          timer.cancel();
          audio.pause();
          audio.setVolume(1);
          sleepAt = null;
          _messages.add('Sleep timer: paused');
          notifyListeners();
        } else if (left.inSeconds < 10) {
          audio.setVolume(left.inMilliseconds / 10000);
        }
      });
    }
    notifyListeners();
  }

  void _onIndex(int? idx) {
    if (sleepAfterSong && _lastIndex != null && idx != _lastIndex) {
      sleepAfterSong = false;
      audio.pause();
      _messages.add('Sleep timer: paused');
    }
    _lastIndex = idx;
    final t = current;
    if (t != null && t.id != _lastRecordedId) {
      _lastRecordedId = t.id;
      _endSession();
      _sessionTrack = t;
      _sessionStart = DateTime.now();
      Store.i.recordPlay(t);
      _consecutiveErrors = 0;
    }
    if (autoplay && idx != null && idx >= _queue.length - 1 && audio.loopMode == LoopMode.off) {
      unawaited(_appendAutoplay());
    }
    _schedulePersist();
    notifyListeners();
  }

  /// Saves how long the previous song was actually listened to.
  void _endSession() {
    final t = _sessionTrack, start = _sessionStart;
    final ms = _listened.elapsedMilliseconds;
    _listened.reset();
    if (audio.playing) _listened.start();
    _sessionTrack = null;
    _sessionStart = null;
    if (t != null && start != null) Stats.i.record(t, start, ms);
  }

  /// Call when the app goes to the background so listening is not lost.
  void checkpoint() {
    final t = _sessionTrack;
    if (t == null) return;
    _endSession();
    _sessionTrack = t;
    _sessionStart = DateTime.now();
  }

  void _onError(PlayerException e) {
    _consecutiveErrors++;
    final t = current;
    _messages.add(t?.remote == true ? 'Could not stream "${t!.title}". Check your internet.' : 'Skipped a song that could not be played.');
    if (_consecutiveErrors < 5 && audio.hasNext) {
      audio.seekToNext();
    } else {
      audio.pause();
    }
  }

  bool _appending = false;
  Future<void> _appendAutoplay() async {
    if (_appending || _queue.isEmpty) return;
    _appending = true;
    try {
      final extra = radioFor(current ?? _queue.last, exclude: _queue.map((t) => t.id).toSet(), count: 6);
      if (extra.isEmpty) return;
      _queue.addAll(extra);
      _original.addAll(extra);
      await audio.addAudioSources(extra.map(_source).toList());
    } catch (_) {
    } finally {
      _appending = false;
      notifyListeners();
    }
  }

  /// Songs similar to [seed]: same artist and album first, then your other
  /// songs, plus full free online songs when you are online.
  List<Track> radioFor(Track seed, {Set<String> exclude = const {}, int count = 25}) {
    final store = Store.i;
    final pool = store.library.where((t) => !exclude.contains(t.id) && t.id != seed.id).toList()..shuffle();
    int score(Track t) => (t.artist == seed.artist ? 4 : 0) + (t.albumKey == seed.albumKey ? 2 : 0) + ((store.playCounts[t.id] ?? 0) > 2 ? 1 : 0);
    pool.sort((a, b) => score(b) - score(a));
    final online = store.online ? store.suggestions.where((t) => !t.previewOnly && !exclude.contains(t.id)).take(count ~/ 5).toList() : <Track>[];
    final out = <Track>[...pool.take(count - online.length)];
    for (var k = 0; k < online.length; k++) {
      out.insert(((k + 1) * 4).clamp(0, out.length), online[k]);
    }
    return out;
  }

  Future<void> startRadio(Track seed) async {
    final list = [seed, ...radioFor(seed)];
    if (seed.remote) {
      final more = await Online.searchAudius(seed.artist, limit: 10).catchError((_) => <Track>[]);
      list.addAll(more.where((t) => t.id != seed.id));
    }
    shuffle = false; // radio keeps its "most similar first" order
    await play(list);
    _messages.add('${seed.title} radio');
  }

  Future<void> _onQueueEnd({bool force = false}) async {
    if (autoplay) {
      await _appendAutoplay();
      if (audio.hasNext) {
        await audio.seekToNext();
        unawaited(audio.play());
        return;
      }
    }
    if (force || audio.processingState == ProcessingState.completed) {
      await audio.pause();
      await audio.seek(Duration.zero, index: 0);
    }
  }

  // ---------- resume where you left off ----------
  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 2), persist);
  }

  Future<void> persist() async {
    try {
      final data = {
        'queue': _queue.map((t) => t.toJson()).toList(),
        'original': _original.map((t) => t.id).toList(),
        'index': audio.currentIndex ?? 0,
        'pos': audio.position.inMilliseconds,
        'shuffle': shuffle,
        'loop': audio.loopMode.index,
        'autoplay': autoplay,
      };
      final tmp = File('${_stateFile.path}.tmp');
      await tmp.writeAsString(jsonEncode(data), flush: true);
      await tmp.rename(_stateFile.path);
    } catch (_) {}
  }

  Future<void> _restore() async {
    try {
      if (!await _stateFile.exists()) return;
      final j = jsonDecode(await _stateFile.readAsString()) as Map<String, dynamic>;
      autoplay = (j['autoplay'] as bool?) ?? true;
      shuffle = (j['shuffle'] as bool?) ?? false;
      final q = ((j['queue'] as List?) ?? const [])
          .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((t) => t.remote || File(t.uri).existsSync())
          .toList();
      if (q.isEmpty) return;
      final byId = {for (final t in q) t.id: t};
      _original = ((j['original'] as List?) ?? const []).map((id) => byId[id]).whereType<Track>().toList();
      if (_original.isEmpty) _original = [...q];
      final idx = ((j['index'] as num?) ?? 0).toInt().clamp(0, q.length - 1);
      _queue.addAll(q);
      _lastRecordedId = q[idx].id;
      _lastIndex = idx;
      await audio.setAudioSources(q.map(_source).toList(),
          initialIndex: idx, initialPosition: Duration(milliseconds: ((j['pos'] as num?) ?? 0).toInt()), preload: false);
      await audio.setLoopMode(LoopMode.values[((j['loop'] as num?) ?? 0).toInt().clamp(0, 2)]);
      _sessionTrack = q[idx];
      _sessionStart = DateTime.now();
    } catch (e) {
      debugPrint('restore failed: $e');
      _queue.clear();
    }
    notifyListeners();
  }

  void setAutoplay(bool v) {
    autoplay = v;
    _schedulePersist();
    notifyListeners();
  }
}
