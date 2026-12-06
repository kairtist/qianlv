import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../api/bili_api.dart';
import '../models/audio_quality.dart';
import '../models/track.dart';
import 'app_settings.dart';
import 'audition_store.dart';
import 'library_store.dart';

/// 下载 + 本地缓存。
///
/// 核心原则：网络只在这一层出现一次。下载完成后，播放永远读本地文件，
/// 再也不需要重新签名、重新请求那个两小时就过期的 URL。
class DownloadManager extends ChangeNotifier {
  final BiliApi api;
  final LibraryStore library;
  final AuditionStore audition;
  final AppSettings settings;

  DownloadManager({
    required this.api,
    required this.library,
    required this.audition,
    required this.settings,
  }) {
    _dio = Dio(
      BaseOptions(
        headers: <String, dynamic>{
          'User-Agent': BiliApi.ua,
          'Referer': BiliApi.referer,
        },
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(minutes: 10),
      ),
    );
  }

  /// 同时下载的数量，可在设置里调整
  int maxConcurrent = 2;

  late final Dio _dio;
  late Directory _dir;

  final Map<String, double> _progress = <String, double>{};
  final Map<String, Completer<bool>> _waiters = <String, Completer<bool>>{};
  final List<Track> _queue = <Track>[];

  /// 单曲临时档位（手动切音质用），key 是 track.id，用完即弃，
  /// 不写回设置——播放页切音质只对这一首生效。
  final Map<String, AudioQuality> _forcedQuality = <String, AudioQuality>{};

  int _running = 0;

  Future<void> init() async {
    final base = await getApplicationDocumentsDirectory();
    _dir = Directory('${base.path}/audio');
    if (!_dir.existsSync()) {
      await _dir.create(recursive: true);
    }

    // 修正脏数据：文件被系统清掉了，但状态还写着“已下载”
    for (final track in <Track>[...library.all, ...audition.all]) {
      final name = track.fileName;
      if (name == null) continue;
      if (!File('${_dir.path}/$name').existsSync()) {
        track
          ..fileName = null
          ..fileSize = 0
          ..status = TrackStatus.idle;
        await _saveTrack(track);
      }
    }
  }

  bool isDownloading(String id) => _progress.containsKey(id);

  double progressOf(String id) => _progress[id] ?? 0.0;

  /// 曲目对应的本地文件（可能还不存在）
  File fileOf(Track track) =>
      File('${_dir.path}/${track.fileName ?? '${track.id}.m4a'}');

  /// 按 id 找曲目：先音频库，再试听列表。
  Track? trackOf(String id) => library.byId(id) ?? audition.byId(id);

  /// 写回曲目状态。
  ///
  /// 曲目可能只在试听列表里（搜出来直接听、还没收藏）。这里不判一下，
  /// 缓存完成的回调会把它顺手塞进音频库——「试听」就变成了「已收藏」。
  Future<void> _saveTrack(Track track) async {
    if (!library.contains(track.id) && audition.contains(track.id)) {
      await audition.put(track);
    } else {
      await library.put(track);
    }
  }

  /// 等待某首歌下载完成。返回 false 表示失败/超时。
  Future<bool> waitFor(String id) {
    final existing = trackOf(id);
    if (existing != null && existing.isCached) {
      return Future<bool>.value(true);
    }
    final completer = _waiters.putIfAbsent(id, () => Completer<bool>());
    return completer.future.timeout(
      const Duration(minutes: 6),
      onTimeout: () => false,
    );
  }

  /// 加入下载队列。已缓存或排队中会直接返回。
  Future<void> enqueue(Track track) async {
    if (track.isCached) {
      _completeWaiter(track.id, true);
      return;
    }
    if (_progress.containsKey(track.id)) return;
    if (_queue.any((t) => t.id == track.id)) return;

    _progress[track.id] = 0.0;
    track.status = TrackStatus.downloading;
    await _saveTrack(track);

    _queue.add(track);
    notifyListeners();
    _pump();
  }

  void _pump() {
    while (_running < maxConcurrent && _queue.isNotEmpty) {
      final track = _queue.removeAt(0);
      _running++;
      unawaited(
        _run(track).whenComplete(() {
          _running--;
          _pump();
        }),
      );
    }
  }

  /// 用指定音质重下这一首。
  ///
  /// 不会立刻打断播放：新文件下到 `.part`，完整了才 rename 覆盖。
  /// 正在播的旧文件因为句柄还在，能一直播到播放器重新加载为止。
  Future<bool> switchQuality(Track track, AudioQuality quality) async {
    if (_progress.containsKey(track.id) || _queue.any((t) => t.id == track.id)) {
      return false;
    }
    _forcedQuality[track.id] = quality;
    _progress[track.id] = 0.0;
    // 不动 track.status：旧文件这时还能正常播，标成 downloading 会让列表
    // 和播放页以为这首没缓存，反而去重新排队
    notifyListeners();

    final completer = Completer<bool>();
    _waiters[track.id] = completer;
    _queue.insert(0, track);
    _pump();
    return completer.future.timeout(
      const Duration(minutes: 6),
      onTimeout: () {
        _waiters.remove(track.id);
        return false;
      },
    );
  }

  Future<void> _run(Track track) async {
    var success = false;
    // 手动切音质时强制重取一次地址：缓存里的那份可能已经放了两小时，
    // auth_key 过期会直接 403，而用户只点了这一次，不该失败
    final forced = _forcedQuality.remove(track.id);
    final wanted = forced ?? settings.audioQuality;
    try {
      final stream = await api.audioStreamFor(
        track.bvid,
        track.cid,
        audioId: wanted.audioId,
        refresh: forced != null,
      );
      final url = stream.url;
      // 无损存成 .flac：容器不一样，叫成 .m4a 播放器会按 AAC 去解，直接不出声
      final name = '${track.id}.${stream.extension}';
      final previous = track.fileName;
      final path = '${_dir.path}/$name';
      final tempPath = '$path.part';

      // 进度回调非常密集，节流到 ~7 次/秒，长列表才不会每帧重建
      var lastNotify = 0;
      await _dio.download(
        url,
        tempPath,
        onReceiveProgress: (received, total) {
          if (total <= 0) return;
          _progress[track.id] = (received / total).clamp(0.0, 1.0);
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotify >= 140) {
            lastNotify = now;
            notifyListeners();
          }
        },
      );

      final temp = File(tempPath);
      if (!temp.existsSync() || temp.lengthSync() == 0) {
        throw BiliException('下载到的文件是空的');
      }
      final target = File(path);
      // rename 是原子替换：就算播放器正开着这个文件，它持有的是旧 inode，
      // 不会被这里打断。先 delete 再 rename 反而会留一个「文件不存在」的空窗
      try {
        await temp.rename(path);
      } on FileSystemException {
        if (target.existsSync()) await target.delete();
        await temp.rename(path);
      }

      // 换档时上一份文件（比如 .m4a → .flac）留着只会占地方，
      // 而且要等 rename 成功之后再删，否则中途失败就两头空
      if (previous != null && previous != name) {
        final stale = File('${_dir.path}/$previous');
        if (stale.existsSync()) {
          try {
            await stale.delete();
          } catch (_) {
            // 删不掉就算了，下一轮 enforceLimit 会带走
          }
        }
      }

      track
        ..fileName = name
        ..fileSize = target.lengthSync()
        ..audioId = stream.id
        ..status = TrackStatus.ready;
      await _saveTrack(track);
      success = true;
      // 下载完检查一次容量，超限就删最旧的
      await enforceLimit(keepId: track.id);
    } catch (error) {
      // 切音质失败时旧文件还在，别把它标成「没缓存」——那会让播放页
      // 以为要去重新下载，其实手上这份还能放
      final old = track.fileName;
      final stillThere = old != null && File('${_dir.path}/$old').existsSync();
      track.status = stillThere ? TrackStatus.ready : TrackStatus.failed;
      await _saveTrack(track);
      debugPrint('下载失败 ${track.id}: $error');
    } finally {
      _progress.remove(track.id);
      _completeWaiter(track.id, success);
      notifyListeners();
    }
  }

  void _completeWaiter(String id, bool success) {
    final completer = _waiters.remove(id);
    if (completer != null && !completer.isCompleted) {
      completer.complete(success);
    }
  }

  /// 是否连着 Wi-Fi / 有线网

  /// 按设置里的上限，从最旧的开始删，直到回到限内。
  /// [keepId] 是刚下完的那首，不参与淘汰。
  Future<void> enforceLimit({String? keepId}) async {
    final limit = settings.cacheLimitBytes;
    if (limit <= 0) return;
    var total = cachedBytes;
    if (total <= limit) return;

    final candidates =
        library.all.where((t) => t.isCached && t.id != keepId).toList()
          ..sort((a, b) => a.addedAt.compareTo(b.addedAt));

    for (final track in candidates) {
      if (total <= limit) break;
      final freed = track.fileSize;
      await deleteFile(track);
      total -= freed;
    }
    notifyListeners();
  }

  /// 删除单曲的本地文件（曲目仍留在音频库，状态回到未缓存）
  Future<void> deleteFile(Track track) async {
    final name = track.fileName;
    if (name != null) {
      final file = File('${_dir.path}/$name');
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (error) {
          debugPrint('删除文件失败: $error');
        }
      }
    }
    track
      ..fileName = null
      ..fileSize = 0
      ..status = TrackStatus.idle;
    await _saveTrack(track);
  }

  /// 清空所有缓存文件，保留收藏列表
  /// 缓存目录当前占用的字节数，只统计已下载完成的音频文件
  int get cachedBytes {
    if (!_dir.existsSync()) return 0;
    var total = 0;
    for (final entity in _dir.listSync()) {
      // flac 也算：漏掉的话无损那份不占额度，容量统计会一路偏低
      if (entity is File &&
          (entity.path.endsWith('.m4a') || entity.path.endsWith('.flac'))) {
        total += entity.lengthSync();
      }
    }
    return total;
  }

  Future<void> clearCache() async {
    if (_dir.existsSync()) {
      for (final entity in _dir.listSync()) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }
    final tracks = library.all
        .map(
          (t) => t
            ..fileName = null
            ..fileSize = 0
            ..status = TrackStatus.idle,
        )
        .toList();
    await library.putAll(tracks);
    notifyListeners();
  }

  void cancelAll() {
    _queue.clear();
  }
}
