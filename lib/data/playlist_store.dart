import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/playlist.dart';

/// 歌单仓库。
///
/// 曲目与歌单是多对多关系：歌单里只存曲目 id，
/// 所以「删除歌单」只解散集合，不动音频库里的文件。
class PlaylistStore extends ChangeNotifier {
  static const String _boxName = 'playlists';

  late final Box<dynamic> _box;

  Future<void> init() async {
    _box = await Hive.openBox<dynamic>(_boxName);
  }

  List<Playlist> get all {
    final list = <Playlist>[];
    for (final value in _box.values) {
      if (value is Map) list.add(Playlist.fromJson(value));
    }
    // 新建的排在后面，符合「歌单按添加顺序」的直觉
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  Playlist? byId(String id) {
    final value = _box.get(id);
    return value is Map ? Playlist.fromJson(value) : null;
  }

  /// 某首歌被哪些歌单收录（用于胶囊多选弹层里的选中态）
  List<String> playlistIdsOf(String trackId) {
    final result = <String>[];
    for (final p in all) {
      if (p.trackIds.contains(trackId)) result.add(p.id);
    }
    return result;
  }

  Future<Playlist> create(String name) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final playlist = Playlist(
      id: 'pl-$now-${_box.length}',
      name: name.trim().isEmpty ? '未命名歌单' : name.trim(),
      createdAt: now,
    );
    await _box.put(playlist.id, playlist.toJson());
    notifyListeners();
    return playlist;
  }

  Future<void> rename(String id, String name) async {
    final playlist = byId(id);
    if (playlist == null) return;
    playlist.name = name.trim().isEmpty ? playlist.name : name.trim();
    await _box.put(id, playlist.toJson());
    notifyListeners();
  }

  /// 删除歌单。曲目仍留在音频库，只是不再属于这个集合。
  Future<void> remove(String id) async {
    await _box.delete(id);
    notifyListeners();
  }

  /// 把一批曲目追加到歌单末尾，已存在的跳过
  Future<int> addTracks(String playlistId, Iterable<String> trackIds) async {
    final playlist = byId(playlistId);
    if (playlist == null) return 0;
    var added = 0;
    for (final id in trackIds) {
      if (!playlist.trackIds.contains(id)) {
        playlist.trackIds.add(id);
        added++;
      }
    }
    if (added > 0) {
      await _box.put(playlistId, playlist.toJson());
      notifyListeners();
    }
    return added;
  }

  Future<void> removeTrack(String playlistId, String trackId) async {
    final playlist = byId(playlistId);
    if (playlist == null) return;
    if (playlist.trackIds.remove(trackId)) {
      await _box.put(playlistId, playlist.toJson());
      notifyListeners();
    }
  }

  /// 把曲目移动到指定位置（0 基），越界自动收敛到合法范围
  Future<void> moveTo(
    String playlistId,
    String trackId,
    int targetIndex,
  ) async {
    final playlist = byId(playlistId);
    if (playlist == null) return;
    final from = playlist.trackIds.indexOf(trackId);
    if (from < 0) return;
    var to = targetIndex.clamp(0, playlist.trackIds.length - 1);
    if (to == from) return;
    playlist.trackIds.removeAt(from);
    playlist.trackIds.insert(to, trackId);
    await _box.put(playlistId, playlist.toJson());
    notifyListeners();
  }

  /// 拖拽排序用
  Future<void> reorder(String playlistId, int from, int to) async {
    final playlist = byId(playlistId);
    if (playlist == null) return;
    if (from < 0 || from >= playlist.trackIds.length) return;
    if (to < 0 || to >= playlist.trackIds.length) return;
    final item = playlist.trackIds.removeAt(from);
    playlist.trackIds.insert(to, item);
    await _box.put(playlistId, playlist.toJson());
    notifyListeners();
  }

  /// 曲目被移出音频库时，同步从所有歌单里摘掉，避免留下空引用
  Future<void> purgeTrack(String trackId) async {
    var changed = false;
    for (final playlist in all) {
      if (playlist.trackIds.remove(trackId)) {
        await _box.put(playlist.id, playlist.toJson());
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }
}
