import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/bili_api.dart';
import '../app.dart';
import '../models/bili_extras.dart';
import '../theme.dart';
import '../widgets/cover_image.dart';
import '../widgets/part_picker_sheet.dart';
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

  Future<void> _add(SearchItem item) async {
    final scope = AppScope.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);

    // 这层遮罩从头到尾只有一个出口。以前只在「多 P」和「出错」两处 pop，
    // 普通单 P 走成功路径就漏了，遮罩挂着不走，返回键又被 PopScope 挡住。
    var dialogOpen = true;
    void closeDialog() {
      if (!dialogOpen) return;
      dialogOpen = false;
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
                  width: 20,
                  height: 20,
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

    try {
      final detail = await scope.api.resolve(item.bvid);

      // 多 P 视频先让用户挑，别一股脑全塞进库里
      Set<int>? picked;
      var autoCache = scope.settings.autoCache;
      if (detail.parts.length > 1) {
        if (!mounted) return;
        // 先让开，选 P 的弹层要压在最上面
        closeDialog();
        final result = await showPartPicker(
          context,
          detail: detail,
          autoCache: scope.settings.autoCache,
        );
        if (result == null || result.isEmpty) return;
        picked = result.cids;
        autoCache = result.autoCache;
      }

      final tracks = detail
          .toTracks()
          .where((t) => picked == null || picked.contains(t.cid))
          .toList();
      if (tracks.isEmpty) return;
      await scope.library.putAll(tracks);
      if (autoCache) {
        for (final track in tracks) {
          await scope.downloads.enqueue(track);
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tracks.length > 1
                ? '已加入 ${tracks.length} 首${autoCache ? '，正在后台缓存' : ''}'
                : (autoCache ? '已加入，正在后台缓存' : '已加入音频库'),
          ),
        ),
      );
    } on BiliException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('解析失败，换一条试试')));
    } finally {
      // 不管走哪条路，遮罩都必须下去
      closeDialog();
    }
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
          onTap: () => _add(item),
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
                const SizedBox(width: 6),
                Icon(
                  Icons.add_circle_outline_rounded,
                  size: 20,
                  color: AppColors.accent.withValues(alpha: 0.9),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
