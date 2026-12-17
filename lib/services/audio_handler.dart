import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'player.dart';

/// Connects the lock screen, notification, headset and Bluetooth buttons to
/// the app's own [Player]. Every button calls the same code as the in-app
/// buttons, so they always behave the same way.
class MokshAudioHandler extends BaseAudioHandler with SeekHandler {
  MokshAudioHandler() {
    final audio = Player.i.audio;
    audio.playbackEventStream.listen((_) => _broadcast(), onError: (Object _) => _broadcast());
    audio.playingStream.listen((_) => _broadcast());
    audio.currentIndexStream.listen((_) => _updateItem());
    audio.durationStream.listen((_) => _updateItem());
    Player.i.addListener(_updateItem);
    _updateItem();
    _broadcast();
  }

  AudioPlayer get _audio => Player.i.audio;

  MediaItem? _lastItem;

  void _updateItem() {
    final t = Player.i.current;
    final tag = t == null ? null : Player.i.mediaFor(t);
    if (tag == null) return;
    final d = _audio.duration;
    final item = (d != null && d > Duration.zero) ? tag.copyWith(duration: d) : tag;
    if (item.id == _lastItem?.id && item.duration == _lastItem?.duration) return;
    _lastItem = item;
    mediaItem.add(item);
    _broadcast();
  }

  void _broadcast() {
    final playing = _audio.playing;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.play,
        MediaAction.pause,
        MediaAction.playPause,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
        MediaAction.stop,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switch (_audio.processingState) {
        ProcessingState.idle => _lastItem == null ? AudioProcessingState.idle : AudioProcessingState.ready,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: playing,
      updatePosition: _audio.position,
      bufferedPosition: _audio.bufferedPosition,
      speed: _audio.speed,
      queueIndex: _audio.currentIndex,
    ));
  }

  @override
  Future<void> play() async {
    if (!_audio.playing) await Player.i.togglePlay();
  }

  @override
  Future<void> pause() => _audio.pause();

  @override
  Future<void> seek(Duration position) => _audio.seek(position);

  @override
  Future<void> skipToNext() => Player.i.next();

  @override
  Future<void> skipToPrevious() => Player.i.previous();

  @override
  Future<void> skipToQueueItem(int index) => Player.i.jumpTo(index);

  @override
  Future<void> stop() async {
    await _audio.pause();
    await Player.i.persist();
    playbackState.add(playbackState.value.copyWith(processingState: AudioProcessingState.idle, playing: false));
    _lastItem = null;
    await super.stop();
  }

  /// Swiping the app away from recents keeps the music playing only while
  /// it is playing, like Spotify.
  @override
  Future<void> onTaskRemoved() async {
    if (!_audio.playing) await stop();
  }
}
