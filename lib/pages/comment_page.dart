import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../api/bili_api.dart';
import '../app.dart';
import '../models/bili_extras.dart';
import '../models/track.dart';
import '../theme.dart';
import '../utils/navigation.dart';
import 'login_page.dart';

/// 评论区。
///
/// 不再是底部弹窗 —— 它是从播放页**左滑翻过来的一整页**，和歌词页一个待遇：
/// 满屏、深底、只有内容在动。所以这里用 Scaffold 的骨架但自己画背景，
/// 顶部只留一个往右的箭头，暗示「划回去」。
class CommentPage extends StatefulWidget {
  final Track track;
  final VoidCallback onClose;

  /// 手指一动就通知这里 —— 传进来的是播放页的横向位移。
  /// 评论是预建的（这样翻页那一下不用现搭列表），
  /// 但只有真的要翻过来了才发请求，免得每次打开播放页都白拉一次评论。
  final Animation<double>? wake;

  const CommentPage({
    super.key,
    required this.track,
    required this.onClose,
    this.wake,
  });

  @override
  State<CommentPage> createState() => _CommentPageState();
}

class _CommentPageState extends State<CommentPage> {
  static const int _pageSize = 20;

  final List<BiliComment> _items = <BiliComment>[];
  final ScrollController _scroll = ScrollController();
  int _aid = 0;
  int _page = 0;
  int _total = 0;
  bool _loading = true;
  bool _hasMore = true;
  bool _started = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final wake = widget.wake;
    if (wake == null) {
      _start();
    } else {
      wake.addListener(_onWake);
    }
  }

  @override
  void dispose() {
    widget.wake?.removeListener(_onWake);
    _scroll.dispose();
    super.dispose();
  }

  void _onWake() {
    if (_started) return;
    // 只在真的滑出去一点之后才拉，手指蹭一下不算
    final v = widget.wake?.value ?? 0;
    if (v > -1) return;
    _start();
  }

  void _start() {
    _started = true;
    widget.wake?.removeListener(_onWake);
    // 等第一帧挂好再取 AppScope，避免在 initState 里做依赖查找
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _init();
    });
  }

  Future<void> _init() async {
    final scope = AppScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _aid = await scope.api.aidOf(widget.track.bvid);
      if (_aid == 0) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = '拿不到这个视频的评论';
        });
        return;
      }
      await _fetch(page: 1, replace: true);
    } on BiliException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '网络异常，评论加载失败';
      });
    }
  }

  Future<void> _refresh() async {
    if (_aid == 0) {
      await _init();
      return;
    }
    await _fetch(page: 1, replace: true);
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore || _aid == 0) return;
    await _fetch(page: _page + 1, replace: false);
  }

  Future<void> _fetch({required int page, required bool replace}) async {
    if (_aid == 0) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final scope = AppScope.of(context);
    try {
      final (items, total) = await scope.api.comments(
        _aid,
        page: page,
        pageSize: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        if (replace) _items.clear();
        // 接口偶尔会跨页返回重复的评论，按「用户 + 时间 + 内容」去重
        final seen = _items
            .map((c) => '${c.user}|${c.ctime}|${c.message}')
            .toSet();
        for (final item in items) {
          if (seen.add('${item.user}|${item.ctime}|${item.message}')) {
            _items.add(item);
          }
        }
        _page = page;
        _total = total;
        _hasMore = items.length >= _pageSize;
        _loading = false;
      });
    } on BiliException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 老数据里可能存的是 http 或协议相对地址，统一成 https，
    // 否则 Android 9+ 直接拒绝明文请求，背景就只剩一块纯黑
    final rawCover = widget.track.cover;
    final coverUrl = rawCover.startsWith('//')
        ? 'https:$rawCover'
        : rawCover.replaceFirst('http://', 'https://');

    return ColoredBox(
      color: AppColors.bg,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // 封面垫在最底下，压得很淡，只借一点颜色，不抢字
          if (coverUrl.isNotEmpty)
            Opacity(
              opacity: AppColors.isLight ? 0.08 : 0.14,
              child: CachedNetworkImage(
                imageUrl: coverUrl,
                fit: BoxFit.cover,
                httpHeaders: const <String, String>{
                  'Referer': 'https://www.bilibili.com/',
                  'User-Agent':
                      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
                },
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  AppColors.bg.withValues(alpha: 0.62),
                  AppColors.bg.withValues(alpha: 0.94),
                  AppColors.bg,
                ],
                stops: const <double>[0, 0.5, 1],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                _header(),
                Expanded(child: _content()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 2, 8, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            // 右向箭头：这一页是从左边翻过来的，划回去就对了
            onPressed: widget.onClose,
            icon: Icon(
              Icons.keyboard_arrow_right_rounded,
              size: 30,
              color: AppColors.textPrimary,
            ),
          ),
          Text('评论', style: AppText.sectionTitle),
          const SizedBox(width: 8),
          Text(
            _total > 0 ? '$_total' : '',
            style: AppText.caption.copyWith(fontSize: 12),
          ),
          const Spacer(),
          Text(
            '按热度 · 只读',
            style: AppText.caption.copyWith(fontSize: 11),
          ),
          SizedBox(
            width: 40,
            height: 40,
            child: IconButton(
              padding: EdgeInsets.zero,
              iconSize: 18,
              splashRadius: 18,
              tooltip: '刷新评论',
              onPressed: _loading ? null : _refresh,
              icon: Icon(
                Icons.refresh_rounded,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    if (_items.isEmpty) {
      if (_loading) {
        return Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.accent,
            ),
          ),
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(_error ?? '还没有评论', style: AppText.caption),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _refresh,
              child: Text(
                '重新加载',
                style: AppText.caption.copyWith(color: AppColors.accent),
              ),
            ),
          ],
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels > n.metrics.maxScrollExtent - 220) {
          _loadMore();
        }
        return false;
      },
      child: ListView.separated(
        controller: _scroll,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        itemCount: _items.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 18),
        itemBuilder: (context, index) {
          if (index == _items.length) return _footer();
          return _row(_items[index]);
        },
      ),
    );
  }

  Widget _footer() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: TextButton(
            onPressed: _loadMore,
            child: Text(
              '加载失败，点我重试',
              style: AppText.caption.copyWith(color: AppColors.accent),
            ),
          ),
        ),
      );
    }

    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 1.8,
              color: AppColors.accent,
            ),
          ),
        ),
      );
    }

    if (_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: TextButton(
            onPressed: _loadMore,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(color: AppColors.line),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            ),
            child: Text(
              '加载更多',
              style: AppText.caption.copyWith(
                color: AppColors.accent,
                fontSize: 12,
              ),
            ),
          ),
        ),
      );
    }

    // 未登录时接口只肯给 3 条热门预览，但总数是准的
    final scope = AppScope.of(context);
    if (!scope.auth.isLogin && _total > _items.length) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: <Widget>[
            Text(
              '未登录只能看 $_total 条里的前 ${_items.length} 条',
              style: AppText.caption.copyWith(fontSize: 11.5, height: 1.6),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await openPage(context, const LoginPage());
                if (mounted) _refresh();
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(color: AppColors.line),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 6,
                ),
              ),
              child: Text(
                '登录后看全部 $_total 条',
                style: AppText.caption.copyWith(
                  color: AppColors.accent,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Text('已经到底了', style: AppText.caption.copyWith(fontSize: 11)),
      ),
    );
  }

  Widget _row(BiliComment comment) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ClipOval(
          child: comment.avatar.isEmpty
              ? Container(
                  width: 32,
                  height: 32,
                  color: AppColors.surfaceHigh,
                  child: Icon(
                    Icons.person_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                )
              : Image.network(
                  comment.avatar,
                  width: 32,
                  height: 32,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 32,
                    height: 32,
                    color: AppColors.surfaceHigh,
                  ),
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Text(
                      comment.user,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: AppColors.textSecondary.withValues(alpha: 0.9),
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    comment.timeText,
                    style: AppText.caption.copyWith(fontSize: 10.5),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                comment.message,
                style: AppText.trackTitle.copyWith(
                  fontSize: 13.5,
                  height: 1.5,
                  fontWeight: FontWeight.w400,
                ),
              ),
              if (comment.like > 0) ...<Widget>[
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.thumb_up_alt_outlined,
                      size: 12,
                      color: AppColors.textSecondary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${comment.like}',
                      style: AppText.caption.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
