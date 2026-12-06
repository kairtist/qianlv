import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/track.dart';

/// 音频库（也就是“播放列表”）：所有收藏过的曲目，无论是否已缓存。
///
/// 它本身就是一个大歌单：顺序可以手动拖，存在 `__order__` 这个特殊键里。
class LibraryStore extends ChangeNotifier {
  static const String _boxName = 'library';

  /// 顺序表专用的 key，不会被当成曲目解析（曲目都是 Map）
  static const String _orderKey = '__order__';

  late final Box<dynamic> _box;

  Future<void> init() async {
    await Hive.initFlutter();
    _box = await Hive.openBox<dynamic>(_boxName);
  }

  List<String> get _order {
    final raw = _box.get(_orderKey);
    if (raw is! List) return <String>[];
    return raw.map((e) => e.toString()).toList();
  }

  Future<void> _saveOrder(List<String> ids) async {
    await _box.put(_orderKey, ids);
  }

  /// 曲目表，按用户拖出来的顺序排列。
  /// 没进顺序表的（老版本数据、刚加进来的）按添加时间接在后面。
  List<Track> get all {
    final map = <String, Track>{};
    for (final value in _box.values) {
      if (value is Map) {
        final track = Track.fromJson(value);
        map[track.id] = track;
      }
    }

    final result = <Track>[];
    for (final id in _order) {
      final track = map.remove(id);
      if (track != null) result.add(track);
    }

    // 老版本没有顺序表：保持「最新加的在上」的老习惯，升级后观感不变。
    // 同一视频的多个分 P addedAt 完全相同，所以要拿 partIndex 再兜一次底，
    // 否则顺序取决于排序算法是否稳定，可能 P3 跑到 P1 前面。
    final rest = map.values.toList()
      ..sort((a, b) {
        final byTime = b.addedAt.compareTo(a.addedAt);
        if (byTime != 0) return byTime;
        final byVideo = a.bvid.compareTo(b.bvid);
        if (byVideo != 0) return byVideo;
        return a.partIndex.compareTo(b.partIndex);
      });
    result.addAll(rest);
    return result;
  }

  /// 已下载到本地的曲目
  List<Track> get cached => all.where((t) => t.isCached).toList();

  Track? byId(String id) {
    final value = _box.get(id);
    return value is Map ? Track.fromJson(value) : null;
  }

  bool contains(String id) => _box.containsKey(id);

  bool get isEmpty => all.isEmpty;

  int get totalBytes {
    var sum = 0;
    for (final track in all) {
      sum += track.fileSize;
    }
    return sum;
  }

  Future<void> put(Track track) async {
    await _box.put(track.id, track.toJson());
    await _appendToOrder(<String>[track.id]);
    notifyListeners();
  }

  Future<void> putAll(Iterable<Track> tracks) async {
    final map = <String, dynamic>{};
    final ids = <String>[];
    for (final track in tracks) {
      final existing = _box.get(track.id);
      if (existing is Map) {
        // 重复加入同一个视频时，新对象是「未缓存」的干净状态，直接写回去
        // 会把已下载的标记和用户改过的名字一起冲掉。这些属于「用户已经
        // 攒下来的东西」，只更新标题/封面/时长这类 B 站那边的内容。
        final prev = Track.fromJson(existing);
        track
          ..fileName = prev.fileName
          ..fileSize = prev.fileSize
          ..status = prev.status
          ..audioId = prev.audioId
          ..customTitle = prev.customTitle;
      }
      map[track.id] = track.toJson();
      ids.add(track.id);
    }
    if (map.isEmpty) return;
    await _box.putAll(map);
    await _appendToOrder(ids);
    notifyListeners();
  }

  /// 新歌插到列表最前面，刚收藏的立刻能看到。
  ///
  /// [ids] 的顺序会被原样保留，所以多 P 视频按 P1→P3 依次排在最上面，
  /// 不会因为倒着插进去而颠倒。
  Future<void> _appendToOrder(List<String> ids) async {
    final order = _order;
    // 还没固化过顺序时不用管，[all] 会按添加时间排
    if (order.isEmpty) return;
    final known = order.toSet();
    final fresh = ids.where(known.add).toList();
    if (fresh.isEmpty) return;
    order.insertAll(0, fresh);
    await _saveOrder(order);
  }

  /// 拖拽排序：把第 from 首挪到第 to 位
  Future<void> reorder(int from, int to) async {
    final ids = all.map((t) => t.id).toList();
    if (from < 0 || from >= ids.length) return;
    if (to < 0) to = 0;
    if (to >= ids.length) to = ids.length - 1;
    if (from == to) return;
    final id = ids.removeAt(from);
    ids.insert(to, id);
    await _saveOrder(ids);
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await _box.delete(id);
    final order = _order;
    if (order.remove(id)) await _saveOrder(order);
    notifyListeners();
  }

  Future<void> clear() async {
    await _box.clear();
    notifyListeners();
  }

  /// 导入备份里的曲目。返回（新增, 跳过）。
  ///
  /// [clearFirst] 为 true 时先清空音频库。
  /// 合并模式下已存在的曲目一律跳过：本地那份可能带着下载标记、改过的歌名，
  /// 用备份覆盖等于把缓存状态抹掉——备份只是备份，不该反过来吃掉现状。
  Future<(int, int)> restore(
    Iterable<Track> tracks, {
    bool clearFirst = false,
  }) async {
    if (clearFirst) await _box.clear();

    final map = <String, dynamic>{};
    final ids = <String>[];
    var skipped = 0;
    for (final track in tracks) {
      if (track.id.isEmpty) continue;
      if (_box.containsKey(track.id)) {
        skipped++;
        continue;
      }
      map[track.id] = track.toJson();
      ids.add(track.id);
    }
    if (map.isNotEmpty) await _box.putAll(map);

    // 把备份里的顺序固化成顺序表：用户按自己熟悉的次序排过，
    // 导入之后不该被 addedAt 重新洗一遍。
    if (ids.isNotEmpty) {
      final order = _order;
      final known = order.toSet();
      final fresh = ids.where(known.add).toList();
      if (fresh.isNotEmpty) {
        await _saveOrder(<String>[...fresh, ...order]);
      }
    }
    notifyListeners();
    return (ids.length, skipped);
  }
}
