import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'player_engine.dart';

/// 把 [PlayerEngine] 的状态翻译成 Android 的 MediaSession 状态。
///
/// 之前用的是 just_audio_background，它是个 2023 年停更的 beta 包，内部
/// 用一层 SwitchAudioHandler 代理状态。在 Android 16（targetSdk 36）上
/// 表现是：歌在放，但服务没起来、通知栏什么都没有。
///
/// 这里自己实现 AudioHandler，播放状态主动推给系统，通知栏、锁屏、
/// 蓝牙按键、控制中心都走同一条链路，出问题也好定位。
class BiyinAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  BiyinAudioHandler(this.engine) {
    engine.addListener(_onEngineChanged);
    engine.player.playbackEventStream.listen(
      _broadcast,
      onError: (Object e, StackTrace st) => debugPrint('播放事件出错: $e'),
    );
    _syncMetadata();
    _broadcast();
  }

  final PlayerEngine engine;

  String? _lastId;

  String _lastStateKey = '';
  DateTime _lastStateAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// 引擎状态变化（切歌、开始加载、暂停）也要推给系统。
  /// 尤其是「下一首还在下载」的时候：这时候如果不上报，
  /// audio_service 会以为播放停了，后台就被系统当缓存进程冻结，
  /// 下载完的瞬间也播不出来，非得等用户把 App 拉回前台。
  void _onEngineChanged() {
    _syncMetadata();
    _broadcast();
  }

  /// 歌曲换了才更新通知上的标题和封面，避免每 200ms 重发一次
  void _syncMetadata() {
    final track = engine.current;
    if (track == null || track.id == _lastId) return;
    _lastId = track.id;
    mediaItem.add(track.toMediaItem());
    final list = engine.queue;
    if (list.isNotEmpty) {
      queue.add(list.map((t) => t.toMediaItem()).toList());
    }
  }

  void _broadcast([PlaybackEvent? event]) {
    final state = event?.processingState ?? engine.player.processingState;
    // 换歌时还在等缓存：上报「正在缓冲且仍在播放」，
    // 让前台服务和 wake lock 一直挂着，别被系统当成后台进程冻住。
    final waiting = engine.loading;
    final playing =
        waiting ||
        (engine.player.playing &&
            state != ProcessingState.idle &&
            state != ProcessingState.completed);

    // 只有一首歌的时候不给上一首/下一首，按钮少一点更好按。
    final canSkip = engine.queue.length > 1;
    //
    // 图标必须自己给。audio_service 自带的 audio_service_pause 这些 drawable
    // 是运行时按名字反射查找的，构建时被当成没引用的资源删掉了，拿到的是 0。
    // 图标为 0 的 action，AOSP 会退化成文字按钮，EMUI / HarmonyOS 直接把按钮
    // 整个丢掉——表现就是「通知有封面、没有按钮、控制中心也不认」。
    // 自己放在 res/drawable-*/ic_media_*.png，并用 res/raw/keep.xml 保住名字。
    final controls = <MediaControl>[
      if (canSkip)
        const MediaControl(
          androidIcon: 'drawable/ic_media_prev',
          label: '上一首',
          action: MediaAction.skipToPrevious,
        ),
      if (playing)
        const MediaControl(
          androidIcon: 'drawable/ic_media_pause',
          label: '暂停',
          action: MediaAction.pause,
        )
      else
        const MediaControl(
          androidIcon: 'drawable/ic_media_play',
          label: '播放',
          action: MediaAction.play,
        ),
      if (canSkip)
        const MediaControl(
          androidIcon: 'drawable/ic_media_next',
          label: '下一首',
          action: MediaAction.skipToNext,
        ),
    ];

    // 睡眠定时的倒计时每秒都会 notify 一次，不节流的话通知栏也跟着每秒刷
    final key =
        '$state|$playing|${engine.index}|$waiting|${engine.current?.id}';
    final now = DateTime.now();
    if (key == _lastStateKey &&
        now.difference(_lastStateAt) < const Duration(milliseconds: 600)) {
      return;
    }
    _lastStateKey = key;
    _lastStateAt = now;

    playbackState.add(
      PlaybackState(
        controls: controls,
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: List<int>.generate(
          controls.length,
          (i) => i,
        ),
        processingState: waiting
            ? AudioProcessingState.buffering
            : switch (state) {
                ProcessingState.idle => AudioProcessingState.idle,
                ProcessingState.loading => AudioProcessingState.loading,
                ProcessingState.buffering => AudioProcessingState.buffering,
                ProcessingState.ready => AudioProcessingState.ready,
                ProcessingState.completed => AudioProcessingState.completed,
              },
        playing: playing,
        updatePosition: engine.player.position,
        bufferedPosition: engine.player.bufferedPosition,
        speed: engine.player.speed,
        queueIndex: engine.index >= 0 ? engine.index : null,
      ),
    );
  }

  @override
  Future<void> play() => engine.resume();

  @override
  Future<void> pause() => engine.pause();

  @override
  Future<void> seek(Duration position) => engine.seek(position);

  @override
  Future<void> skipToNext() => engine.next();

  @override
  Future<void> skipToPrevious() => engine.previous();

  @override
  Future<void> stop() async {
    await engine.pause();
    await super.stop();
  }
}
