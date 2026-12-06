import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/bili_api.dart';
import '../app.dart';
import '../models/bili_extras.dart';
import '../models/track.dart';
import '../theme.dart';
import '../widgets/cover_image.dart';
import '../widgets/gradient_button.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/part_picker_sheet.dart';
import '../widgets/track_info_sheet.dart';
import 'add_page.dart';

/// 搜索页。
///
/// 一个输入框兼容两件事：粘贴 BV 号 / 链接就直接进解析页，
/// 输入普通文字就搜 B 站视频。
class SearchView extends StatefulWidget {
  const SearchView({super.key});

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  List<SearchItem> _items = <SearchItem>[];
  bool _loading = false;
  bool _loadingMore = false;
  bool _searched = false;
  String? _error;
  int _page = 1;
  String _keyword = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // 有内容时才显示清空按钮，所以要跟着输入重建
    _controller.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  static final RegExp _bvPattern = RegExp(r'BV[0-9A-Za-z]{10}');
  static final RegExp _avPattern = RegExp(r'^av\d+', caseSensitive: false);

  /// 判断输入的是不是「可以直接解析」的东西
  bool _looksLikeTarget(String text) {
    final t = text.trim();
    return _bvPattern.hasMatch(t) ||
        _avPattern.hasMatch(t) ||
        t.contains('bilibili.com') ||
        t.contains('b23.tv');
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    if (_looksLikeTarget(text)) {
      _focus.unfocus();
      await openAddPage(context, initialText: text);
      return;
    }
    await _search();
  }

  Future<void> _search({bool more = false}) async {
    final keyword = _controller.text.trim();
    if (keyword.isEmpty) return;
    if (!more) {
      setState(() {
        _loading = true;
        _error = null;
        _searched = true;
        _page = 1;
        _keyword = keyword;
        _items = <SearchItem>[];
      });
    } else {
      setState(() => _loadingMore = true);
    }

    final scope = AppScope.of(context);
    try {
      final result = await scope.api.search(
        keyword,
        page: more ? _page + 1 : 1,
      );
      if (!mounted) return;
      if (!more) unawaited(scope.settings.pushSearchHistory(keyword));
      setState(() {
        if (more) {
          _page += 1;
          _items = <SearchItem>[..._items, ...result];
        } else {
          _items = result;
        }
        _loading = false;
        _loadingMore = false;
      });
    } on BiliException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '网络异常，换 wifi 或稍后重试';
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  /// 弹那个「正在解析」的遮罩，返回关闭函数。
  ///
  /// 原来这段写在 _add 里，现在播放、加库、看详情三条路都要用，
  /// 抽出来免得三份一模一样的 dialog。
  void Function() _showResolving() {
    final navigator = Navigator.of(context, rootNavigator: true);
    var open = true;
    void close() {
      if (!open) return;
      open = false;
      if (navigator.mounted) navigator.pop();
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: AppColors.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 14),
                Text('正在解析…', style: AppText.caption),
              ],
            ),
          ),
        ),
      ),
    );
    return close;
  }

  /// 解析出这条搜索结果对应的曲目。多 P 时先让用户挑。
  Future<List<Track>?> _resolveTracks(
    SearchItem item,
    void Function() closeDialog,
  ) async {
    final scope = AppScope.of(context);
    final detail = await scope.api.resolve(item.bvid);

    // 多 P 视频先让用户挑，别一股脑全塞进去
    Set<int>? picked;
    if (detail.parts.length > 1) {
      if (!mounted) return null;
      // 先让开，选 P 的弹层要压在最上面
      closeDialog();
      final result = await showPartPicker(
        context,
        detail: detail,
        autoCache: false,
      );
      if (result == null || result.isEmpty) return null;
      picked = result.cids;
    }

    final tracks = detail
        .toTracks()
        .where((t) => picked == null || picked.contains(t.cid))
        .toList();
    return tracks.isEmpty ? null : tracks;
  }

  /// 点一下：能听就先听。
  ///
  /// 没收藏过的进试听列表，播放队列也指向它；已经在库里的直接用库里那份，
  /// 免得同一首歌存两处、缓存状态还打架。
  Future<void> _play(SearchItem item) async {
    final scope = AppScope.of(context);
    final closeDialog = _showResolving();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final tracks = await _resolveTracks(item, closeDialog);
      if (tracks == null) return;
      final first = tracks.first;
      // 已经在库里或试听列表里的，直接播本地那一份。它身上带着缓存状态，
      // 换成刚解析出来的新对象，播放引擎会以为没下过，白白再下一次。
      final local = scope.downloads.trackOf(first.id);
      if (local != null) {
        final fromList = scope.library.contains(first.id)
            ? scope.library.all
            : scope.audition.all;
        closeDialog();
        if (!mounted) return;
        await scope.player.playTrack(local, from: fromList);
        return;
      }
      await scope.audition.putAll(tracks);
      closeDialog();
      if (!mounted) return;
      await scope.player.playTrack(first, from: scope.audition.all);
    } on BiliException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('解析失败，换一条试试')));
    } finally {
      closeDialog();
    }
  }

  /// 加进音频库。[cache] 为 true 时同时入队缓存。
  Future<void> _add(
    SearchItem item, {
    bool cache = false,
    bool pickPlaylist = false,
  }) async {
    final scope = AppScope.of(context);
    final closeDialog = _showResolving();
    final messenger = ScaffoldMessenger.of(context);

    try {
      final tracks = await _resolveTracks(item, closeDialog);
      if (tracks == null) return;

      // _resolveTracks 给的是「刚搜到的那一份」，身上没有任何本地缓存状态。
      // 如果这首歌已经在试听列表里下完了，直接用它会得到一条 isCached=false
      // 的记录——播放时又从头下一遍，看起来就像「收藏之后重新缓存了一次」。
      // 所以先换回本地那份（下载器里最新、带 filePath 的那一条）。
      final merged = <Track>[
        for (final track in tracks) scope.downloads.trackOf(track.id) ?? track,
      ];

      await scope.library.putAll(merged);
      // 已经躺在试听列表里的，收藏之后就摘掉，不然两边各有一份
      for (final track in merged) {
        await scope.audition.remove(track.id);
      }
      if (cache) {
        for (final track in merged) {
          await scope.downloads.enqueue(track);
        }
      }
      closeDialog();
      if (!mounted) return;
      if (pickPlaylist) {
        await showPlaylistPicker(
          context,
          trackIds: tracks.map((t) => t.id).toList(),
        );
        return;
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tracks.length > 1
                ? '已加入 ${tracks.length} 首${cache ? '，正在后台缓存' : ''}'
                : (cache ? '已加入，正在后台缓存' : '已加入音频库'),
          ),
        ),
      );
    } on BiliException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('解析失败，换一条试试')));
    } finally {
      closeDialog();
    }
  }

  /// 看这首歌的完整信息。
  Future<void> _detail(SearchItem item) async {
    final scope = AppScope.of(context);
    final closeDialog = _showResolving();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final tracks = await _resolveTracks(item, closeDialog);
      if (tracks == null) return;
      final track = scope.library.byId(tracks.first.id) ?? tracks.first;
      closeDialog();
      if (!mounted) return;
      showTrackInfoSheet(context, scope, track);
    } on BiliException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('解析失败，换一条试试')));
    } finally {
      closeDialog();
    }
  }

  /// 三点菜单。功能刻意少：播放、加到歌单、缓存、详情。
  /// 分享 / 不喜欢 / 稍后播放这些我们没有对应的东西，不做摆设。
  void _menu(SearchItem item) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        Widget itemRow({
          required IconData icon,
          required String title,
          String? sub,
          required VoidCallback onTap,
        }) {
          return ListTile(
            leading: Icon(icon, color: AppColors.textPrimary),
            title: Text(title, style: AppText.trackTitle),
            subtitle: sub == null ? null : Text(sub, style: AppText.caption),
            onTap: () {
              Navigator.pop(sheetContext);
              onTap();
            },
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SheetHandle(),
                Container(height: 1, color: AppColors.line),
                itemRow(
                  icon: Icons.play_arrow_rounded,
                  title: '播放',
                  sub: '先听，不收藏',
                  onTap: () => _play(item),
                ),
                itemRow(
                  icon: Icons.playlist_add_rounded,
                  title: '添加到歌单',
                  sub: '会同时收藏进音频库',
                  onTap: () => _add(
                    item,
                    cache: AppScope.of(context).settings.autoCache,
                    pickPlaylist: true,
                  ),
                ),
                itemRow(
                  icon: Icons.download_rounded,
                  title: '下载缓存',
                  sub: '收藏并缓存到本地',
                  onTap: () => _add(item, cache: true),
                ),
                itemRow(
                  icon: Icons.info_outline_rounded,
                  title: '歌曲详情',
                  onTap: () => _detail(item),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: <Widget>[
        _searchBar(),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      style: AppText.trackTitle.copyWith(fontSize: 14),
                      cursorColor: AppColors.accent,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '搜关键词，或粘贴 BV 号 / 链接',
                        hintStyle: AppText.caption.copyWith(fontSize: 13),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  if (_controller.text.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _controller.clear();
                        setState(() {});
                      },
                      child: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: _submit,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: kAccentGradient,
              ),
              child: const Icon(
                Icons.arrow_forward_rounded,
                size: 20,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: AppColors.accent,
          ),
        ),
      );
    }
    if (_error != null) {
      return _hint(_error!, Icons.wifi_off_rounded, showRetry: true);
    }
    if (!_searched) {
      return _historyOrHint();
    }
    if (_items.isEmpty) {
      return _hint(
        '没搜到「$_keyword」，换个词试试',
        Icons.sentiment_dissatisfied_rounded,
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels > n.metrics.maxScrollExtent - 300 &&
            !_loadingMore &&
            !_loading) {
          _search(more: true);
        }
        return false;
      },
      child: ListView.builder(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 130),
        itemCount: _items.length + 1,
        itemBuilder: (context, index) {
          if (index == _items.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: _loadingMore
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      )
                    : Text('没有更多了', style: AppText.caption),
              ),
            );
          }
          return _item(_items[index]);
        },
      ),
    );
  }

  /// 没搜过的时候：有历史就列历史，没有就给一句提示
  Widget _historyOrHint() {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) {
        final history = scope.settings.searchHistory;
        if (history.isEmpty) {
          return _hint('输入关键词搜视频，\n或者直接粘贴 BV 号 / 链接添加', Icons.search_rounded);
        }
        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 130),
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '最近搜索',
                  style: AppText.caption.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: scope.settings.clearSearchHistory,
                  child: Text(
                    '清空',
                    style: AppText.caption.copyWith(color: AppColors.accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: history
                  .map(
                    (word) => GestureDetector(
                      onTap: () {
                        _controller.text = word;
                        _controller.selection = TextSelection.collapsed(
                          offset: word.length,
                        );
                        _submit();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Text(
                          word,
                          style: AppText.caption.copyWith(
                            fontSize: 12.5,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        );
      },
    );
  }

  Widget _hint(String text, IconData icon, {bool showRetry = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 40,
              color: AppColors.textSecondary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(height: 1.6),
            ),
            if (showRetry) ...<Widget>[
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () => _search(),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.line),
                  foregroundColor: AppColors.textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _item(SearchItem item) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _play(item),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                CoverImage(url: item.cover, size: 66, radius: 11),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.trackTitle.copyWith(
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              item.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${item.playText} 播放',
                            style: AppText.caption.copyWith(fontSize: 11),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            item.durationText,
                            style: AppText.caption.copyWith(fontSize: 11),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                // 三点：图标看着小，但热区给到 56×66（和封面同高）。
                // compact 会把它压到 40 左右，手指一歪就落到整行上直接播放，
                // 所以这里反过来放大，让「点空」不成立。
                SizedBox(
                  width: 56,
                  height: 66,
                  child: IconButton(
                    onPressed: () => _menu(item),
                    tooltip: '更多',
                    padding: EdgeInsets.zero,
                    splashRadius: 28,
                    constraints: const BoxConstraints.tightFor(
                      width: 56,
                      height: 66,
                    ),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 22,
                      color: AppColors.textSecondary.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
