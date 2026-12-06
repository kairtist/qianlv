import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/track.dart';

/// 试听列表：在搜索页点开、但还没收藏的歌。
///
/// 单独存一份，是因为语义不一样——这里的东西是「听过就走」的，
/// 不该混进收藏，也不该被备份带走。播放队列指向它，所以它必须能
/// 交出完整的 [Track]（这首歌可能压根不在音频库里）。
///
/// 不设上限：每首只是几百字节的 json，没有音频文件；真要喜欢，
/// 用户自然会去收藏，没收藏的留着也不碍事。
class AuditionStore extends ChangeNotifier {
  static const String boxName = 'audition';

  /// 首页「切换歌单」里用它当特殊项
  static const String specialId = '__audition__';

  static const String _orderKey = '__order__';

  late final Box<dynamic> _box;

  Future<void> init() async {
    _box = await Hive.openBox<dynamic>(boxName);
  }

  List<String> get _order {
    final raw = _box.get(_orderKey);
    if (raw is! List) return <String>[];
    return raw.map((e) => e.toString()).toList();
  }

  /// 最新的排在最前面。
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
    // 顺序表没覆盖到的（理论上不会有）垫在最后，总比丢了好
    result.addAll(map.values);
    return result;
  }

  int get length => all.length;

  bool contains(String id) => _box.containsKey(id);

  Track? byId(String id) {
    final value = _box.get(id);
    return value is Map ? Track.fromJson(value) : null;
  }

  /// 放进试听列表。已经在里面就提到最前面，不重复。
  Future<void> put(Track track) async {
    await _box.put(track.id, track.toJson());
    final order = _order..remove(track.id);
    order.insert(0, track.id);
    await _box.put(_orderKey, order);
    notifyListeners();
  }

  Future<void> putAll(Iterable<Track> tracks) async {
    for (final track in tracks) {
      await _box.put(track.id, track.toJson());
    }
    final ids = tracks.map((t) => t.id).toList();
    final order = _order..removeWhere(ids.contains);
    order.insertAll(0, ids);
    await _box.put(_orderKey, order);
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await _box.delete(id);
    final order = _order..remove(id);
    await _box.put(_orderKey, order);
    notifyListeners();
  }

  Future<void> clear() async {
    await _box.clear();
    notifyListeners();
  }
}
