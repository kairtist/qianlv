import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/audition_store.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../theme.dart';
import '../utils/exporter.dart';
import '../utils/format.dart';
import '../widgets/announce_banner.dart';
import '../widgets/gradient_button.dart';
import '../widgets/mini_player.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/rename_dialog.dart';
import '../widgets/track_tile.dart';
import '../widgets/track_info_sheet.dart';
import 'search_page.dart';
import 'settings_page.dart';

/// 主界面：三页横滑（搜索 / 音频库 / 设置），顶栏三个圆钮常驻。
///
/// 音频库本身就是歌单，选中的歌单只是给这个列表换一份内容，
/// 所以没有单独的「歌单页」。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const int _searchIndex = 0;
  static const int _libraryIndex = 1;
  static const int _settingsIndex = 2;

  final PageController _pages = PageController(initialPage: _libraryIndex);

  int _index = _libraryIndex;

  /// null = 全部音频库
  String? _playlistId;

  /// 只显示已缓存
  bool _cachedOnly = false;

  bool _selecting = false;
  final Set<String> _selected = <String>{};

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  // ---------- 导航 ----------

  void _go(int index) {
    if (index == _index) return;
    HapticFeedback.selectionClick();
    _exitSelect();
    setState(() => _index = index);
    _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _onPageChanged(int index) {
    if (index == _index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _exitSelect();
    setState(() => _index = index);
  }

  // ---------- 当前列表 ----------

  String _currentName(AppScope scope) {
    if (_playlistId == null) return '音频库';
    return scope.playlists.byId(_playlistId!)?.name ?? '音频库';
  }

  List<Track> _tracksOf(AppScope scope) {
    // 试听列表是独立的一份：里面的歌可能还没收藏，库里根本没有
    if (_playlistId == AuditionStore.specialId) {
      return scope.audition.all;
    }
    final selected = _playlistId == null
        ? null
        : scope.playlists.byId(_playlistId!);
    if (selected == null) {
      return _cachedOnly ? scope.library.cached : scope.library.all;
    }
    final result = <Track>[];
    for (final id in selected.trackIds) {
      final track = scope.library.byId(id);
      if (track == null) continue;
      if (_cachedOnly && !track.isCached) continue;
      result.add(track);
    }
    return result;
  }

  bool get _canReorder =>
      !_cachedOnly &&
      !_selecting &&
      _playlistId != AuditionStore.specialId;

  // ---------- 构建 ----------

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        scope.library,
        // 试听列表也得听：不然搜完点一首，切到「试听列表」还是空的，
        // 因为没人在它变化时重建这一页。
        scope.audition,
        scope.announce,
        scope.player,
        scope.downloads,
        scope.playlists,
        scope.settings,
      ]),
      builder: (context, _) {
        return PopScope(
          canPop: _index == _libraryIndex,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _go(_libraryIndex);
          },
          child: Scaffold(
            body: Column(
              children: <Widget>[
                _topBar(scope),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: _onPageChanged,
                    physics: const BouncingScrollPhysics(),
                    children: <Widget>[
                      const SearchView(),
                      _libraryBody(scope),
                      const SettingsView(),
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: const MiniPlayer(),
          ),
        );
      },
    );
  }

  Widget _topBar(AppScope scope) {
    final topInset = MediaQuery.paddingOf(context).top;
    final isLibrary = _index == _libraryIndex;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, topInset + 8, 14, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: isLibrary
                  ? InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _showSwitcher(scope),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                _currentName(scope),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 24,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.expand_more_rounded,
                              size: 21,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    )
                  : Text(
                      _index == _searchIndex ? '搜索' : '设置',
                      style: TextStyle(
                        fontSize: 24,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
            ),
          ),
          _NavButton(
            icon: Icons.search_rounded,
            active: _index == _searchIndex,
            onTap: () => _go(_searchIndex),
          ),
          const SizedBox(width: 10),
          _NavButton(
            icon: Icons.library_music_rounded,
            active: _index == _libraryIndex,
            onTap: () => _go(_libraryIndex),
          ),
          const SizedBox(width: 10),
          _NavButton(
            icon: Icons.settings_rounded,
            active: _index == _settingsIndex,
            onTap: () => _go(_settingsIndex),
          ),
        ],
      ),
    );
  }

  // ---------- 音频库 ----------

  Widget _libraryBody(AppScope scope) {
    final tracks = _tracksOf(scope);

    return CustomScrollView(
      key: const PageStorageKey<String>('library'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: <Widget>[
        if (_selecting)
          SliverToBoxAdapter(child: _selectionHeader(scope))
        else
          SliverToBoxAdapter(child: _subtitleRow(scope, tracks.length)),
        // 远程公告条：只在这页显示，关掉后记 id 不再出现
        if (!_selecting && scope.announce.current != null)
          SliverToBoxAdapter(
            child: AnnounceBanner(
              announce: scope.announce.current!,
              onDismiss: scope.announce.dismiss,
            ),
          ),
        if (_cachedOnly && !_selecting)
          SliverToBoxAdapter(child: _cachedChip(tracks.length)),
        if (tracks.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: _emptyState(scope))
        else if (_canReorder)
          SliverReorderableList(
            itemCount: tracks.length,
            onReorderStart: (_) => HapticFeedback.mediumImpact(),
            onReorderEnd: (_) => HapticFeedback.lightImpact(),
            onReorderItem: (from, to) {
              if (_playlistId == null) {
                scope.library.reorder(from, to);
              } else {
                scope.playlists.reorder(_playlistId!, from, to);
              }
            },
            proxyDecorator: _dragProxy,
            itemBuilder: (context, index) =>
                _buildTile(context, scope, tracks, index),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              return _buildTile(context, scope, tracks, index);
            }, childCount: tracks.length),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ],
    );
  }

  Widget _subtitleRow(AppScope scope, int count) {
    final inAudition = _playlistId == AuditionStore.specialId;
    final text = count == 0
        ? (inAudition ? '搜一首听听，点开过的会留在这里' : '把 B 站视频变成你的私人电台')
        : (inAudition
              ? '$count 首 · 还没收藏，右上角可以转正'
              : '$count 首 · ${formatBytes(scope.library.totalBytes)}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Text(text, style: AppText.caption),
    );
  }

  Widget _cachedChip(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => setState(() => _cachedOnly = false),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '只看已缓存 · $count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.close_rounded, size: 14, color: AppColors.accent),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTile(
    BuildContext context,
    AppScope scope,
    List<Track> list,
    int index,
  ) {
    final track = list[index];
    final isSel = _selected.contains(track.id);
    return TrackTile(
      key: ValueKey<String>(track.id),
      trailing: _canReorder
          ? ReorderableDragStartListener(index: index, child: _dragHandle())
          : null,
      track: track,
      isCurrent: scope.player.current?.id == track.id,
      isPlaying: scope.player.isPlaying,
      downloadProgress: scope.downloads.progressOf(track.id),
      isDownloading: scope.downloads.isDownloading(track.id),
      selected: _selecting ? isSel : null,
      compact: scope.settings.compactList,
      onTap: () {
        if (_selecting) {
          _toggleSelect(track.id);
        } else {
          scope.player.playTrack(track, from: list);
        }
      },
      // 长按就是多选，只做这一件事；具体动作收进三点菜单
      onLongPress: () {
        if (_selecting) return;
        HapticFeedback.mediumImpact();
        setState(() {
          _selecting = true;
          _selected
            ..clear()
            ..add(track.id);
        });
      },
      onMore: _selecting ? null : () => _showTrackSheet(scope, track),
    );
  }

  Widget _dragHandle() {
    // 贴在行尾，宽度只留出图标 + 一点可抓范围，不占正文空间
    return SizedBox(
      width: 26,
      height: 40,
      child: Icon(
        Icons.drag_handle_rounded,
        size: 17,
        color: AppColors.textSecondary.withValues(alpha: 0.32),
      ),
    );
  }

  /// 拖动时浮起来的那一行：轻微放大 + 投影
  Widget _dragProxy(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeOut.transform(animation.value);
        return Transform.scale(
          scale: 1 + 0.03 * t,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (AppColors.isLight ? 0.18 : 0.45) * t,
                  ),
                  blurRadius: 26 * t,
                  offset: Offset(0, 12 * t),
                ),
              ],
            ),
            child: child,
          ),
        );
      },
    );
  }

  // ---------- 歌单切换 ----------

  void _showSwitcher(AppScope scope) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheet) {
            final playlists = scope.playlists.all;
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const SheetHandle(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 2, 12, 6),
                      child: Row(
                        children: <Widget>[
                          Text('切换歌单', style: AppText.sectionTitle),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () async {
                              final name = await askPlaylistName(context);
                              if (name == null) return;
                              final created = await scope.playlists.create(
                                name,
                              );
                              if (!sheetContext.mounted) return;
                              setState(() {
                                _playlistId = created.id;
                                _cachedOnly = false;
                              });
                              setSheet(() {});
                            },
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(
                              '新建',
                              style: TextStyle(color: AppColors.accent),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: <Widget>[
                          _switchRow(
                            title: '全部音频库',
                            count: scope.library.all.length,
                            selected: _playlistId == null,
                            onTap: () {
                              setState(() => _playlistId = null);
                              Navigator.pop(sheetContext);
                            },
                          ),
                          _switchRow(
                            title: '试听列表',
                            count: scope.audition.length,
                            selected: _playlistId == AuditionStore.specialId,
                            onTap: () {
                              setState(() {
                                _playlistId = AuditionStore.specialId;
                                _cachedOnly = false;
                              });
                              Navigator.pop(sheetContext);
                            },
                          ),
                          for (final p in playlists)
                            _switchRow(
                              title: p.name,
                              count: p.trackIds.length,
                              selected: _playlistId == p.id,
                              onTap: () {
                                setState(() {
                                  _playlistId = p.id;
                                  _cachedOnly = false;
                                });
                                Navigator.pop(sheetContext);
                              },
                              onLongPress: () =>
                                  _playlistMenu(scope, p, setSheet),
                            ),
                        ],
                      ),
                    ),
                    Container(height: 1, color: AppColors.line),
                    SwitchListTile(
                      value: _cachedOnly,
                      activeThumbColor: Colors.white,
                      activeTrackColor: AppColors.accent,
                      title: Text('只看已缓存', style: AppText.trackTitle),
                      subtitle: Text('过滤掉还没下到本地的歌', style: AppText.caption),
                      onChanged: (v) {
                        setState(() => _cachedOnly = v);
                        Navigator.pop(sheetContext);
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _switchRow({
    required String title,
    required int count,
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 13, 20, 13),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.trackTitle.copyWith(
                  color: selected ? AppColors.accent : AppColors.textPrimary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            Text('$count', style: AppText.caption),
            if (selected) ...<Widget>[
              const SizedBox(width: 8),
              Icon(Icons.check_rounded, size: 17, color: AppColors.accent),
            ],
          ],
        ),
      ),
    );
  }

  void _playlistMenu(AppScope scope, Playlist p, StateSetter setSheet) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SheetHandle(),
              ListTile(
                leading: Icon(
                  Icons.drive_file_rename_outline_rounded,
                  color: AppColors.textPrimary,
                ),
                title: Text('重命名', style: AppText.trackTitle),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final name = await askPlaylistName(context, initial: p.name);
                  if (name == null) return;
                  await scope.playlists.rename(p.id, name);
                  setSheet(() {});
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFFF6B6B),
                ),
                title: Text(
                  '删除歌单',
                  style: AppText.trackTitle.copyWith(
                    color: const Color(0xFFFF6B6B),
                  ),
                ),
                subtitle: Text('歌还在音频库里', style: AppText.caption),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await scope.playlists.remove(p.id);
                  if (_playlistId == p.id) {
                    setState(() => _playlistId = null);
                  }
                  setSheet(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- 多选 ----------

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
        if (_selected.isEmpty) _selecting = false;
      } else {
        _selected.add(id);
      }
    });
  }

  void _exitSelect() {
    if (!_selecting && _selected.isEmpty) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  Widget _selectionHeader(AppScope scope) {
    final total = _tracksOf(scope).length;
    final allSelected = _selected.length == total && total > 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Row(
        children: <Widget>[
          IconButton(
            icon: const Icon(Icons.close_rounded),
            color: AppColors.textPrimary,
            onPressed: _exitSelect,
          ),
          Text('已选 ${_selected.length}', style: AppText.sectionTitle),
          const Spacer(),
          TextButton(
            onPressed: () {
              setState(() {
                if (allSelected) {
                  _selected.clear();
                } else {
                  _selected
                    ..clear()
                    ..addAll(_tracksOf(scope).map((t) => t.id));
                }
              });
            },
            child: Text(
              allSelected ? '取消全选' : '全选',
              style: TextStyle(color: AppColors.accent),
            ),
          ),
          // 批量动作统一收在这颗三点里，底部不再放一条操作栏
          IconButton(
            icon: const Icon(Icons.more_vert_rounded),
            color: AppColors.textSecondary,
            onPressed: _selected.isEmpty
                ? null
                : () => _showBatchSheet(scope),
          ),
        ],
      ),
    );
  }

  /// 多选模式的三点菜单。重命名是单曲动作，批量下置灰不给用。
  void _showBatchSheet(AppScope scope) {
    final ids = _selected.toList();
    final cached = ids
        .map(scope.library.byId)
        .whereType<Track>()
        .where((t) => t.isCached)
        .toList();
    final notCached = ids.length - cached.length;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        Widget item({
          required IconData icon,
          required String title,
          String? sub,
          bool enabled = true,
          Color? color,
          VoidCallback? onTap,
        }) {
          final c = enabled
              ? (color ?? AppColors.textPrimary)
              : AppColors.textSecondary.withValues(alpha: 0.35);
          return ListTile(
            leading: Icon(icon, color: c),
            title: Text(title, style: AppText.trackTitle.copyWith(color: c)),
            subtitle: sub == null ? null : Text(sub, style: AppText.caption),
            onTap: enabled
                ? () {
                    Navigator.pop(sheetContext);
                    onTap?.call();
                  }
                : null,
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '已选 ${ids.length} 首',
                      style: AppText.sectionTitle,
                    ),
                  ),
                ),
                Container(height: 1, color: AppColors.line),
                item(
                  icon: Icons.playlist_add_rounded,
                  title: '收藏到歌单',
                  onTap: () => showPlaylistPicker(context, trackIds: ids),
                ),
                item(
                  icon: Icons.download_rounded,
                  title: notCached > 0 ? '缓存 $notCached 首' : '缓存',
                  sub: notCached > 0 ? '已缓存的会自动跳过' : '选中的都已缓存',
                  enabled: notCached > 0,
                  onTap: () => _batchCache(scope, ids),
                ),
                item(
                  icon: Icons.delete_sweep_rounded,
                  title: cached.isNotEmpty
                      ? '删除 ${cached.length} 首的缓存'
                      : '删除缓存',
                  sub: cached.isNotEmpty ? '只删文件，歌还留在库里' : '选中的没有已缓存的',
                  enabled: cached.isNotEmpty,
                  onTap: () => _batchDeleteCache(scope, cached),
                ),
                item(
                  icon: Icons.playlist_remove_rounded,
                  title: '从音频库移出',
                  sub: '可勾选是否同时删掉音频文件',
                  onTap: () => _batchRemove(scope, ids),
                ),
                Container(height: 1, color: AppColors.line),
                item(
                  icon: Icons.edit_rounded,
                  title: '重命名',
                  sub: '一次只能改一首，先退出多选再点条目的三点',
                  enabled: false,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _batchCache(AppScope scope, List<String> ids) async {
    var queued = 0;
    for (final id in ids) {
      final track = scope.library.byId(id);
      if (track == null || track.isCached) continue;
      await scope.downloads.enqueue(track);
      queued++;
    }
    if (!mounted) return;
    _exitSelect();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(queued > 0 ? '已加入队列，正在缓存 $queued 首' : '选中的都已缓存'),
      ),
    );
  }

  Future<void> _batchDeleteCache(AppScope scope, List<Track> cached) async {
    final total = cached.fold<int>(0, (sum, t) => sum + t.fileSize);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('删除缓存？', style: AppText.sectionTitle),
        content: Text(
          '${cached.length} 首的音频文件（共 ${formatBytes(total)}）会从手机里删掉，'
          '歌还留在音频库里，想听可以重新缓存。',
          style: AppText.caption.copyWith(height: 1.6),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('删除', style: TextStyle(color: const Color(0xFFFF6B6B))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    for (final track in cached) {
      await scope.downloads.deleteFile(track);
    }
    if (!mounted) return;
    _exitSelect();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已删除 ${cached.length} 首的缓存')));
  }

  Future<void> _batchRemove(AppScope scope, List<String> ids) async {
    final inAudition = _playlistId == AuditionStore.specialId;
    final cached = ids
        .map((id) => scope.library.byId(id) ?? scope.audition.byId(id))
        .whereType<Track>()
        .where((t) => t.isCached)
        .toList();
    final total = cached.fold<int>(0, (sum, t) => sum + t.fileSize);
    var deleteFile = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(
            inAudition ? '从试听列表移除？' : '从音频库移出？',
            style: AppText.sectionTitle,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                inAudition
                    ? '${ids.length} 首会从试听列表移除，收藏的歌不受影响。'
                    : '${ids.length} 首会从音频库和所有歌单里移除。',
                style: AppText.caption.copyWith(height: 1.6),
              ),
              if (cached.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setDialogState(() => deleteFile = !deleteFile),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            value: deleteFile,
                            activeColor: AppColors.accent,
                            side: BorderSide(color: AppColors.line, width: 1.4),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (v) =>
                                setDialogState(() => deleteFile = v ?? false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '同时删除音频文件（${formatBytes(total)}）',
                            style: AppText.caption,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text('移出', style: TextStyle(color: AppColors.accent)),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    for (final id in ids) {
      final track = scope.library.byId(id) ?? scope.audition.byId(id);
      if (deleteFile && track != null && track.isCached) {
        await scope.downloads.deleteFile(track);
      }
      if (inAudition) {
        await scope.audition.remove(id);
      } else {
        await scope.library.remove(id);
        await scope.playlists.purgeTrack(id);
      }
      scope.player.removeFromQueue(id);
    }
    if (!mounted) return;
    _exitSelect();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已移出 ${ids.length} 首')));
  }

  /// 改一首的名字。改完把播放器里持有的那份也换掉，不然界面显示的还是旧名。
  Future<void> _renameTrack(AppScope scope, Track track) async {
    final value = await showRenameDialog(context, track);
    if (value == null || !mounted) return;
    final fresh = scope.library.byId(track.id);
    if (fresh == null) return;
    fresh.rename(value);
    await scope.library.put(fresh);
    scope.player.replaceCurrent(fresh);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          value.isEmpty ? '已恢复自动名字' : '已改名为「${fresh.displayTitle}」',
        ),
      ),
    );
  }

  // ---------- 空状态 ----------

  Widget _emptyState(AppScope scope) {
    final libraryEmpty = scope.library.all.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (libraryEmpty)
            // 一次都没存过歌时才会看到，是全 app 最空的一屏，放她正合适。
            // 歌单空、缓存空那两种是局部状态，还用图标，别抢戏。
            Image.asset(
              'assets/portrait.webp',
              width: 168,
              height: 168,
              fit: BoxFit.contain,
            )
          else
            Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accent.withValues(alpha: 0.12),
              ),
              child: Icon(
                Icons.graphic_eq_rounded,
                size: 40,
                color: AppColors.accent,
              ),
            ),
          const SizedBox(height: 22),
          Text(
            libraryEmpty ? '还没有音频' : (_cachedOnly ? '还没有缓存' : '这个歌单还是空的'),
            style: AppText.sectionTitle.copyWith(fontSize: 17),
          ),
          const SizedBox(height: 8),
          Text(
            libraryEmpty
                ? '去搜索页粘贴 B 站链接或 BV 号，\n也可以直接搜关键词'
                : (_cachedOnly
                      ? '点开任意一首开始播放，\n播放时会自动缓存到本地'
                      : '在歌曲的三点菜单里，可以收藏到这个歌单'),
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(height: 1.6),
          ),
          if (libraryEmpty) ...<Widget>[
            const SizedBox(height: 24),
            GradientButton(
              label: '去搜索',
              icon: Icons.search_rounded,
              onTap: () => _go(_searchIndex),
            ),
          ],
        ],
      ),
    );
  }

  // ---------- 单曲菜单 ----------

  void _showTrackSheet(AppScope scope, Track track) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.sectionTitle,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.isCached
                            ? '${track.author} · 已缓存 ${formatBytes(track.fileSize)}'
                            : '${track.author} · 未缓存',
                        style: AppText.caption,
                      ),
                    ],
                  ),
                ),
                Container(height: 1, color: AppColors.line),
                ListTile(
                  leading: Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.textPrimary,
                  ),
                  title: Text('详情', style: AppText.trackTitle),
                  subtitle: Text(
                    '完整标题、音质、BV 号',
                    style: AppText.caption,
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    // 等菜单收完再弹，两个面板叠着会闪一下
                    await Future<void>.delayed(
                      const Duration(milliseconds: 180),
                    );
                    if (!mounted) return;
                    showTrackInfoSheet(context, scope, track);
                  },
                ),
                if (scope.audition.contains(track.id) &&
                    !scope.library.contains(track.id))
                  ListTile(
                    leading: Icon(
                      Icons.library_add_rounded,
                      color: AppColors.accent,
                    ),
                    title: Text('收藏到音频库', style: AppText.trackTitle),
                    subtitle: Text(
                      '从试听列表转正，之后出现在全部音频里',
                      style: AppText.caption,
                    ),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      // 列表里这条可能是缓存完成前的旧快照，
                      // 换回下载器里最新的那条再入库，缓存状态才不会丢
                      final latest =
                          scope.downloads.trackOf(track.id) ?? track;
                      await scope.library.put(latest);
                      await scope.audition.remove(track.id);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已收藏「${track.displayTitle}」')),
                      );
                    },
                  ),
                ListTile(
                  leading: Icon(
                    Icons.playlist_add_rounded,
                    color: AppColors.textPrimary,
                  ),
                  title: Text('收藏到歌单', style: AppText.trackTitle),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    showPlaylistPicker(context, trackIds: <String>[track.id]);
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.edit_rounded,
                    color: AppColors.textPrimary,
                  ),
                  title: Text('重命名', style: AppText.trackTitle),
                  subtitle: Text(
                    '只改这首歌的名字，不影响 B 站',
                    style: AppText.caption,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _renameTrack(scope, track);
                  },
                ),
                ListTile(
                  leading: Icon(
                    track.isCached
                        ? Icons.delete_outline_rounded
                        : Icons.download_rounded,
                    color: AppColors.textPrimary,
                  ),
                  title: Text(
                    track.isCached ? '删除这首歌的缓存' : '下载到本地',
                    style: AppText.trackTitle,
                  ),
                  subtitle: Text(
                    track.isCached ? '只删文件，歌还留在音频库' : '缓存后可离线播放',
                    style: AppText.caption,
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (track.isCached) {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          backgroundColor: AppColors.surfaceHigh,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                          title: Text('删除缓存？', style: AppText.sectionTitle),
                          content: Text(
                            '「${track.displayTitle}」的音频文件（${formatBytes(track.fileSize)}）'
                            '会从手机里删掉，歌还留在音频库里。',
                            style: AppText.caption.copyWith(height: 1.6),
                          ),
                          actions: <Widget>[
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext, false),
                              child: const Text('取消'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext, true),
                              child: Text(
                                '删除',
                                style: TextStyle(
                                  color: const Color(0xFFFF6B6B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) await scope.downloads.deleteFile(track);
                    } else {
                      await scope.downloads.enqueue(track);
                    }
                  },
                ),
                if (track.isCached) ...<Widget>[
                  ListTile(
                    leading: Icon(
                      Icons.save_alt_rounded,
                      color: AppColors.textPrimary,
                    ),
                    title: Text('导出到文件夹', style: AppText.trackTitle),
                    subtitle: Text('选一个文件夹，存档成 m4a', style: AppText.caption),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      showExportSingle(context, track);
                    },
                  ),
                ],
                ListTile(
                  leading: Icon(
                    Icons.playlist_remove_rounded,
                    color: AppColors.textPrimary,
                  ),
                  title: Text(
                    scope.audition.contains(track.id) &&
                            !scope.library.contains(track.id)
                        ? '从试听列表移除'
                        : '从音频库移除',
                    style: AppText.trackTitle,
                  ),
                  subtitle: Text('可选择是否同时删掉音频文件', style: AppText.caption),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _confirmRemove(scope, track);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmRemove(AppScope scope, Track track) async {
    final inAudition =
        scope.audition.contains(track.id) &&
        !scope.library.contains(track.id);
    var deleteFile = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          backgroundColor: AppColors.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            inAudition ? '从试听列表移除？' : '从音频库移除？',
            style: AppText.sectionTitle,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                track.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(
                  color: AppColors.textPrimary,
                  height: 1.5,
                ),
              ),
              if (track.isCached) ...<Widget>[
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => deleteFile = !deleteFile),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            value: deleteFile,
                            activeColor: AppColors.accent,
                            side: BorderSide(color: AppColors.line, width: 1.4),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (v) =>
                                setState(() => deleteFile = v ?? false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '同时删除音频文件（${formatBytes(track.fileSize)}）',
                            style: AppText.caption,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text('移除', style: TextStyle(color: AppColors.accent)),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (deleteFile) await scope.downloads.deleteFile(track);
    if (inAudition) {
      await scope.audition.remove(track.id);
    } else {
      await scope.library.remove(track.id);
      await scope.playlists.purgeTrack(track.id);
    }
    scope.player.removeFromQueue(track.id);
  }
}

/// 顶栏圆钮。当前页那一颗套一圈细描边，按下立刻缩小一点，
/// 松手弹回——点没点到不用等页面起来才知道。
class _NavButton extends StatefulWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _NavButton({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        scale: _pressed ? 0.9 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surface,
            border: Border.all(
              color: active ? AppColors.accent : AppColors.line,
              width: active ? 1.4 : 1,
            ),
          ),
          child: AnimatedScale(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            scale: active ? 1 : 0.96,
            child: Icon(
              widget.icon,
              size: 20,
              color: active ? AppColors.accent : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
