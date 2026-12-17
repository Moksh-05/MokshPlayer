import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'store.dart';

/// Wraps just_audio with a Spotify style queue, autoplay, sleep timer,
/// and restoring where you left off after the app is closed.
class Player extends ChangeNotifier {
  Player._();
  static final Player i = Player._();

  final AudioPlayer audio = AudioPlayer(
    handleInterruptions: true,
    androidApplyAudioAttributes: true,
    handleAudioSessionActivation: true,
  );

  /// The queue in play order as we built it (shuffle is handled by just_audio).
  final List<Track> _queue = [];
  List<Track> get queue => List.unmodifiable(_queue);

  bool autoplay = true;
  Timer? _sleepTimer;
  DateTime? sleepAt;
  bool sleepAfterSong = false;
  final _messages = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;
  int? _lastRecordedIndex;
  String? _lastRecordedId;
  int _consecutiveErrors = 0;
  late File _stateFile;
  Timer? _persistTimer;

  Track? get current {
    final idx = audio.currentIndex;
    if (idx == null || idx < 0 || idx >= _queue.length) return null;
    return _queue[idx];
  }

  /// Tracks after the current one, in the order they will actually play.
  List<(int, Track)> get upNext {
    final st = audio.sequenceState;
    final idx = audio.currentIndex;
    if (idx == null || _queue.isEmpty) return [];
    final order = audio.shuffleModeEnabled ? st.shuffleIndices : List.generate(_queue.length, (k) => k);
    final pos = order.indexOf(idx);
    if (pos < 0) return [];
    return [for (final k in order.skip(pos + 1)) if (k < _queue.length) (k, _queue[k])];
  }

  Future<void> init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    final dir = await getApplicationSupportDirectory();
    _stateFile = File('${dir.path}/player.json');

    audio.currentIndexStream.listen(_onIndex);
    audio.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        _onQueueEnd();
      }
      _schedulePersist();
      notifyListeners();
    });
    audio.errorStream.listen(_onError);
    audio.sequenceStateStream.listen((_) => notifyListeners());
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

  AudioSource _source(Track t) => AudioSource.uri(
        t.remote ? Uri.parse(t.uri) : Uri.file(t.uri),
        tag: _media(t),
      );

  int _playToken = 0;

  /// Plays [tracks] starting at [index]. Missing local files are skipped.
  /// Tapping songs quickly is safe: only the last tap wins.
  /// Shuffle stays on if you turned it on, like Spotify.
  Future<void> play(List<Track> tracks, {int index = 0, bool shuffle = false}) async {
    if (tracks.isEmpty) return;
    final token = ++_playToken;
    try {
      final start = tracks[index.clamp(0, tracks.length - 1)];
      final usable = tracks.where((t) => t.remote || File(t.uri).existsSync()).toList();
      if (usable.isEmpty) {
        _messages.add('That song is no longer on your phone. Pull down on Library to refresh.');
        return;
      }
      final shuffleOn = shuffle || audio.shuffleModeEnabled;
      var startIndex = shuffle ? Random().nextInt(usable.length) : usable.indexOf(start);
      if (startIndex < 0) startIndex = 0;
      _queue
        ..clear()
        ..addAll(usable);
      _consecutiveErrors = 0;
      await audio.setAudioSources(usable.map(_source).toList(), initialIndex: startIndex, preload: false);
      if (token != _playToken) return;
      if (shuffleOn) {
        await audio.shuffle(); // keeps the chosen song first
        await audio.setShuffleModeEnabled(true);
      }
      if (token != _playToken) return;
      unawaited(audio.play());
    } on PlayerInterruptedException {
      // A newer tap replaced this one. Nothing to do.
    } catch (e) {
      if (token == _playToken) _messages.add('Could not play this song.');
      debugPrint('play failed: $e');
    } finally {
      notifyListeners();
    }
  }

  Future<void> playOne(Track t) => play([t]);

  Future<void> playNext(Track t) async {
    if (_queue.isEmpty) return play([t]);
    final idx = (audio.currentIndex ?? -1) + 1;
    _queue.insert(idx, t);
    await audio.insertAudioSource(idx, _source(t));
    _messages.add('Playing next: ${t.title}');
    notifyListeners();
  }

  Future<void> addToQueue(Track t) async {
    if (_queue.isEmpty) return play([t]);
    _queue.add(t);
    await audio.addAudioSource(_source(t));
    _messages.add('Added to queue');
    notifyListeners();
  }

  Future<void> removeAt(int queueIndex) async {
    if (queueIndex < 0 || queueIndex >= _queue.length || queueIndex == audio.currentIndex) return;
    _queue.removeAt(queueIndex);
    await audio.removeAudioSourceAt(queueIndex);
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
        await audio.seek(Duration.zero, index: audio.effectiveIndices.firstOrNull ?? 0);
      }
      unawaited(audio.play());
    }
  }

  /// Spotify behaviour: previous restarts the song if more than 3s in.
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

  Future<void> toggleShuffle() async {
    final on = !audio.shuffleModeEnabled;
    if (on) await audio.shuffle();
    await audio.setShuffleModeEnabled(on);
    notifyListeners();
  }

  Future<void> cycleRepeat() async {
    const order = [LoopMode.off, LoopMode.all, LoopMode.one];
    final next = order[(order.indexOf(audio.loopMode) + 1) % order.length];
    await audio.setLoopMode(next);
    notifyListeners();
  }

  void setSleepTimer(Duration? d, {bool endOfSong = false}) {
    _sleepTimer?.cancel();
    sleepAt = null;
    sleepAfterSong = endOfSong;
    if (d != null) {
      sleepAt = DateTime.now().add(d);
      _sleepTimer = Timer(d, () {
        audio.pause();
        sleepAt = null;
        _messages.add('Sleep timer: paused');
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void _onIndex(int? idx) {
    if (sleepAfterSong && _lastRecordedIndex != null && idx != _lastRecordedIndex) {
      sleepAfterSong = false;
      audio.pause();
    }
    final t = current;
    if (t != null && (idx != _lastRecordedIndex || t.id != _lastRecordedId)) {
      _lastRecordedIndex = idx;
      _lastRecordedId = t.id;
      Store.i.recordPlay(t);
      _consecutiveErrors = 0;
    }
    // Keep autoplay ahead of the end of the queue.
    if (autoplay && idx != null && !audio.hasNext && audio.loopMode == LoopMode.off) {
      unawaited(_appendAutoplay());
    }
    _schedulePersist();
    notifyListeners();
  }

  void _onError(PlayerException e) {
    _consecutiveErrors++;
    final t = current;
    _messages.add(t?.remote == true
        ? 'Could not stream "${t!.title}". Check your internet.'
        : 'Skipped a song that could not be played.');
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
      final store = Store.i;
      final have = _queue.map((t) => t.id).toSet();
      final seed = current ?? _queue.last;
      final local = store.library.where((t) => !have.contains(t.id)).toList()..shuffle();
      // Same artist first, then anything, then online suggestions.
      local.sort((a, b) => (b.artist == seed.artist ? 1 : 0) - (a.artist == seed.artist ? 1 : 0));
      final extra = <Track>[
        ...store.suggestions.where((t) => !have.contains(t.id) && !t.previewOnly).take(store.online ? 2 : 0),
        ...local.take(5),
      ];
      if (extra.isEmpty) return;
      _queue.addAll(extra);
      await audio.addAudioSources(extra.map(_source).toList());
    } catch (_) {
    } finally {
      _appending = false;
      notifyListeners();
    }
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
        'index': audio.currentIndex ?? 0,
        'pos': audio.position.inMilliseconds,
        'shuffle': audio.shuffleModeEnabled,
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
      final q = ((j['queue'] as List?) ?? const [])
          .map((e) => Track.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((t) => t.remote || File(t.uri).existsSync())
          .toList();
      if (q.isEmpty) return;
      final idx = ((j['index'] as num?) ?? 0).toInt().clamp(0, q.length - 1);
      _queue.addAll(q);
      _lastRecordedIndex = idx;
      _lastRecordedId = q[idx].id;
      await audio.setAudioSources(q.map(_source).toList(),
          initialIndex: idx, initialPosition: Duration(milliseconds: ((j['pos'] as num?) ?? 0).toInt()), preload: false);
      await audio.setLoopMode(LoopMode.values[((j['loop'] as num?) ?? 0).toInt().clamp(0, 2)]);
      if (j['shuffle'] == true) await audio.setShuffleModeEnabled(true);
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
