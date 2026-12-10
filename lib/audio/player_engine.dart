import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/download_manager.dart';
import '../models/audio_quality.dart';
import '../models/track.dart';
import '../utils/notification_permission.dart';

enum PlayRepeatMode { off, one, all }

/// 界面上只暴露这三种，一个按钮循环切换。
/// 内部仍然是 shuffle + repeatMode 两个开关组合出来的。
enum PlayerPlayMode { sequence, one, shuffle }

/// 播放器。只负责“把本地文件播出来”，不认识任何网络地址。
class PlayerEngine extends ChangeNotifier {
  final DownloadManager downloads;

  final AudioPlayer player = AudioPlayer();

  Track? current;
  List<Track> queue = <Track>[];
  int index = -1;

  PlayRepeatMode repeatMode = PlayRepeatMode.all;
  bool shuffle = false;

  bool loading = false;
  String? error;

  /// 正在换这一首的音质（重下音轨）。界面上给个提示，别让按钮看起来没反应
  bool switchingQuality = false;

  bool _handlingCompletion = false;

  /// 音源是否已经加载进播放器。启动时恢复「上次那首」只填 current，
  /// 不碰播放器，等用户真的按播放再加载。
  bool _sourceLoaded = false;

  /// 上一次真正装进播放器、能出声的那首。
  ///
  /// 切歌时界面立刻就换成新歌的卡片了，但音源要等缓存下完才换。这段时间
  /// 播放器里还是这一首；万一新歌缓存失败，就用它把界面和声音一起还原，
  /// 免得出现「显示的是 A，响的是 B，B 还没声」。
  Track? _lastGood;

  /// 每次加载自增。连续点「下一首」时，只有最后一次的结果算数，
  /// 否则先发起的那个请求后返回，会把界面拽回中间某一首。
  int _loadToken = 0;

  /// 待恢复的播放位置
  Duration? _resumeAt;

  /// 音源是否已加载（启动恢复的那首在用户按播放前是 false）
  bool get sourceLoaded => _sourceLoaded;

  /// 播放倍率
  double _speed = 1.0;

  double get speed => _speed;

  Future<void> setSpeed(double value) async {
    _speed = value.clamp(0.5, 2.0);
    await player.setSpeed(_speed);
    notifyListeners();
  }

  // ---------- 睡眠定时 ----------

  Timer? _sleepTimer;
  Duration? _sleepRemaining;

  /// 「播完这首就停」：不按时间，等当前这首自然放完再收工
  bool _stopAfterCurrent = false;

  bool get sleepActive => _sleepTimer != null;

  bool get stopAfterCurrent => _stopAfterCurrent;

  Duration? get sleepRemaining => _sleepRemaining;

  /// 两种定时互斥：同时开着的话，「还剩 12 分」和「播完这首」到底听谁的
  /// 说不清楚，索性勾上一个就把另一个撤掉。
  void setStopAfterCurrent(bool value) {
    _stopAfterCurrent = value;
    if (value) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      _sleepRemaining = null;
    }
    notifyListeners();
  }

  /// 到点后音量慢慢降下去再暂停，比突然掐断舒服
  void startSleepTimer(Duration total) {
    _sleepTimer?.cancel();
    _stopAfterCurrent = false;
    var left = total;
    _sleepRemaining = left;
    notifyListeners();
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      left -= const Duration(seconds: 1);
      if (left <= Duration.zero) {
        timer.cancel();
        _sleepTimer = null;
        _sleepRemaining = null;
        notifyListeners();
        unawaited(_fadeOutAndPause());
        return;
      }
      _sleepRemaining = left;
      notifyListeners();
    });
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepRemaining = null;
    notifyListeners();
  }

  /// 切歌前把旧那首淡出两百毫秒，比直接掐断舒服，也避免两首声音打架。
  Future<void> _fadeOutQuick() async {
    final base = player.volume;
    for (var i = 4; i >= 0; i--) {
      await player.setVolume(base * i / 4);
      await Future<void>.delayed(const Duration(milliseconds: 45));
    }
    await player.setVolume(base);
  }

  /// 新歌没准备好，退回上一首。
  ///
  /// 此时播放器里持有的还是上一首的音源（根本没换过），所以只要把界面
  /// 指回去、重新放起来就行，不用重新加载。
  Future<void> _rollbackToLastGood() async {
    final prev = _lastGood;
    if (prev == null || !_sourceLoaded) return;
    current = prev;
    final at = queue.indexWhere((t) => t.id == prev.id);
    if (at >= 0) index = at;
    await player.setVolume(1.0);
    unawaited(player.play().catchError((Object _) {}));
    notifyListeners();
  }

  Future<void> _fadeOutAndPause() async {
    final base = player.volume;
    for (var i = 10; i >= 0; i--) {
      await player.setVolume(base * i / 10);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    await player.pause();
    await player.setVolume(base);
    notifyListeners();
  }

  PlayerEngine({required this.downloads}) {
    player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _handleCompletion();
      }
      notifyListeners();
    });

    player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        error = '播放出错了，重试一下';
        notifyListeners();
      },
    );
  }

  /// 切歌时这一首的缓存进度（0~1）。不在缓存中就是 0。
  double get cacheProgress {
    final t = current;
    if (t == null || !loading) return 0;
    return downloads.progressOf(t.id);
  }

  /// 用户改了名字后，把播放器里持有的那份曲目换成新的，
  /// 不然界面（标题、通知栏）显示的还是旧名。
  void replaceCurrent(Track track) {
    if (current?.id != track.id) return;
    current = track;
    final at = queue.indexWhere((t) => t.id == track.id);
    if (at >= 0) queue[at] = track;
    notifyListeners();
  }

  bool get isPlaying => player.playing;

  bool get hasTrack => current != null;

  Duration get position => player.position;

  Duration? get duration => player.duration;

  Stream<Duration> get positionStream => player.positionStream;

  Stream<PlayerState> get stateStream => player.playerStateStream;

  /// 播放一首歌。[from] 是它所在的列表，用来支持上一首/下一首。
  Future<void> playTrack(Track track, {List<Track>? from}) async {
    final list = from ?? <Track>[track];
    queue = list.isEmpty ? <Track>[track] : List<Track>.from(list);
    index = queue.indexWhere((t) => t.id == track.id);
    if (index < 0) {
      queue = <Track>[track];
      index = 0;
    }
    current = track;
    _resumeAt = null;
    notifyListeners();
    await _load(track);
  }

  /// 启动时把上次那首放回界面，但不自动播：
  /// 只填 current，音源等用户真的按播放时再加载。
  void restoreLast(Track track, Duration position, {List<Track>? from}) {
    queue = (from == null || from.isEmpty)
        ? <Track>[track]
        : List<Track>.from(from);
    index = queue.indexWhere((t) => t.id == track.id);
    if (index < 0) {
      queue = <Track>[track];
      index = 0;
    }
    current = track;
    _resumeAt = position > Duration.zero ? position : null;
    _sourceLoaded = false;
    notifyListeners();
  }

  Future<void> _load(
    Track track, {
    bool autoplay = true,
    Duration? startAt,
  }) async {
    loading = true;
    error = null;

    // 界面早就换成新歌了，声音不能还挂在上一首上，否则就是「看得见听不见」。
    // 换音质时是同一首歌重载，不能停，否则音乐会有个多余的空档。
    final token = ++_loadToken;
    final sameTrack = _sourceLoaded && _lastGood?.id == track.id;
    if (!sameTrack && _sourceLoaded && player.playing) {
      await _fadeOutQuick();
      await player.pause();
    }
    notifyListeners();

    // 本地没有就当场缓存，缓存完再播。播放过程完全离线。
    if (!track.isCached) {
      final waiting = downloads.waitFor(track.id);
      await downloads.enqueue(track);
      await waiting;
      if (token != _loadToken) return;
      final latest = downloads.trackOf(track.id);
      if (latest == null || !latest.isCached) {
        loading = false;
        error = '缓存失败，先回到上一首';
        await _rollbackToLastGood();
        notifyListeners();
        return;
      }
      final refreshed = current;
      if (refreshed != null && refreshed.id == latest.id) {
        current = latest;
      }
    }

    final file = downloads.fileOf(track);
    if (!file.existsSync()) {
      loading = false;
      error = '本地文件不见了，先回到上一首';
      await _rollbackToLastGood();
      notifyListeners();
      return;
    }

    if (token != _loadToken) return;

    try {
      await player.setAudioSource(
        AudioSource.file(file.path, tag: track.toMediaItem()),
      );
      _sourceLoaded = true;
      _lastGood = current ?? track;
      await player.setSpeed(_speed);
      if (startAt != null && startAt > Duration.zero) {
        await player.seek(startAt);
      }
      _resumeAt = null;
      loading = false;
      notifyListeners();
      // 第一次真正开始播的时候再问通知权限：这时候用户刚点了播放，
      // 弹「要允许通知吗」不会显得莫名其妙
      unawaited(NotificationPermission.requestOnce());
      if (autoplay) {
        // play() 的 Future 要等到暂停/播完才结束，所以不能 await。
        // 在后台被系统拦下来时（比如焦点被别的 App 占着），
        // 这里至少能把原因记下来，而不是静悄悄什么都不发生。
        unawaited(
          player.play().catchError((Object e) {
            error = '播放没启动，点一下播放键试试';
            loading = false;
            notifyListeners();
          }),
        );
      }
    } catch (e) {
      loading = false;
      error = '播放失败：$e';
      await _rollbackToLastGood();
      notifyListeners();
    }
  }

  /// 换这一首的音质。
  ///
  /// 千律播放只读本地文件，所以「切音质」= 重下这一首对应的音轨，
  /// 下完再从原来的位置接着播。旧文件在新文件落盘前一直可用，
  /// 所以这段时间音乐不会停。
  Future<void> switchQuality(AudioQuality quality) async {
    final track = current;
    if (track == null || switchingQuality) return;
    // 已经是这一档、文件也在，就别白下一遍
    if (track.isCached && track.audioId == quality.audioId) return;

    switchingQuality = true;
    error = null;
    notifyListeners();

    final position = player.position;
    final wasPlaying = player.playing;
    final ok = await downloads.switchQuality(track, quality);

    switchingQuality = false;
    if (!ok) {
      error = '切换音质失败，检查网络后再试';
      notifyListeners();
      return;
    }

    final refreshed = downloads.trackOf(track.id);
    if (refreshed == null) {
      notifyListeners();
      return;
    }
    current = refreshed;
    final at = queue.indexWhere((t) => t.id == refreshed.id);
    if (at >= 0) queue[at] = refreshed;
    await _load(refreshed, startAt: position, autoplay: wasPlaying);
    notifyListeners();
  }

  Future<void> toggle() async {
    if (current == null) return;
    // 正在给新歌做准备，这时候点播放只会把还没换掉的上一首放出来，
    // 界面显示的是新歌，声音是旧的——正是要避免的那种错位。
    if (loading) return;
    // 启动时恢复的那首还没进播放器，第一次按播放才去加载
    if (!_sourceLoaded) {
      await _load(current!, startAt: _resumeAt);
      return;
    }
    if (player.playing) {
      await player.pause();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      unawaited(player.play());
    }
    notifyListeners();
  }

  /// 通知栏 / 锁屏 / 控制中心按下播放
  Future<void> resume() async {
    if (current == null) return;
    if (loading) return;
    if (!_sourceLoaded) {
      await _load(current!, startAt: _resumeAt);
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero);
    }
    await player.play();
    notifyListeners();
  }

  /// 通知栏 / 锁屏 / 控制中心按下暂停
  Future<void> pause() async {
    await player.pause();
    notifyListeners();
  }

  Future<void> seek(Duration position) async {
    await player.seek(position);
  }

  Future<void> next({bool auto = false}) async {
    if (queue.isEmpty) return;
    if (shuffle && queue.length > 1) {
      var candidate = index;
      final random = Random();
      while (candidate == index) {
        candidate = random.nextInt(queue.length);
      }
      index = candidate;
    } else {
      index = (index + 1) % queue.length;
    }
    current = queue[index];
    _resumeAt = null;
    notifyListeners();
    await _load(current!);
  }

  /// 上一首。
  ///
  /// 按钮沿用音乐播放器的老规矩：播过 3 秒先回本曲开头。
  /// 但手势下滑是「翻上一首」的意思，用户不会想在这里重播当前这首，
  /// 所以手势传 force: true 跳过这条。
  Future<void> previous({bool force = false}) async {
    if (queue.isEmpty) return;
    if (!force && player.position.inSeconds > 3) {
      await player.seek(Duration.zero);
      return;
    }
    if (shuffle && queue.length > 1) {
      var candidate = index;
      final random = Random();
      while (candidate == index) {
        candidate = random.nextInt(queue.length);
      }
      index = candidate;
    } else {
      index = (index - 1 + queue.length) % queue.length;
    }
    current = queue[index];
    _resumeAt = null;
    notifyListeners();
    await _load(current!);
  }

  /// 当前对外呈现的播放模式
  PlayerPlayMode get playMode {
    if (shuffle) return PlayerPlayMode.shuffle;
    if (repeatMode == PlayRepeatMode.one) return PlayerPlayMode.one;
    return PlayerPlayMode.sequence;
  }

  /// 列表循环 → 单曲循环 → 随机 → 列表循环
  void cyclePlayMode() {
    switch (playMode) {
      case PlayerPlayMode.sequence:
        repeatMode = PlayRepeatMode.one;
        shuffle = false;
      case PlayerPlayMode.one:
        repeatMode = PlayRepeatMode.all;
        shuffle = true;
      case PlayerPlayMode.shuffle:
        repeatMode = PlayRepeatMode.all;
        shuffle = false;
    }
    notifyListeners();
  }

  void cyclePlayRepeatMode() {
    repeatMode = switch (repeatMode) {
      PlayRepeatMode.all => PlayRepeatMode.one,
      PlayRepeatMode.one => PlayRepeatMode.off,
      PlayRepeatMode.off => PlayRepeatMode.all,
    };
    notifyListeners();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    notifyListeners();
  }

  /// 自动下一首。关掉后一首播完就停。
  bool autoNext = true;

  void setAutoNext(bool value) {
    autoNext = value;
    notifyListeners();
  }

  /// 设置页里的「播放模式」：0 顺序 1 单曲 2 随机
  void setDefaultRepeatIndex(int index) {
    switch (index) {
      case 1:
        repeatMode = PlayRepeatMode.one;
        shuffle = false;
      case 2:
        repeatMode = PlayRepeatMode.all;
        shuffle = true;
      default:
        repeatMode = PlayRepeatMode.all;
        shuffle = false;
    }
    notifyListeners();
  }

  Future<void> _handleCompletion() async {
    if (_handlingCompletion) return;
    _handlingCompletion = true;
    try {
      // 「播完这首就停」优先于一切循环模式：单曲循环、列表循环都得让路，
      // 不然勾了它还在那儿一首接一首，这个勾就等于没勾。
      if (_stopAfterCurrent) {
        _stopAfterCurrent = false;
        await _fadeOutAndPause();
        await player.seek(Duration.zero);
        notifyListeners();
        return;
      }
      if (repeatMode == PlayRepeatMode.one) {
        await player.seek(Duration.zero);
        unawaited(player.play());
        return;
      }
      if (!autoNext) {
        await player.pause();
        await player.seek(Duration.zero);
        return;
      }
      final isLast = index >= queue.length - 1;
      if (repeatMode == PlayRepeatMode.off && isLast) {
        await player.pause();
        await player.seek(Duration.zero);
        return;
      }
      await next(auto: true);
    } finally {
      _handlingCompletion = false;
    }
  }

  /// 从队列里移除一首（比如删除缓存后）
  void removeFromQueue(String id) {
    final removedIndex = queue.indexWhere((t) => t.id == id);
    if (removedIndex < 0) return;
    queue.removeAt(removedIndex);
    if (removedIndex < index) index--;
    if (queue.isEmpty) {
      index = -1;
      current = null;
    } else if (index >= queue.length) {
      index = queue.length - 1;
      current = queue[index];
    }
    notifyListeners();
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }
}
