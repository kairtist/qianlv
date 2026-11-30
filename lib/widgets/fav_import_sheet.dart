import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models/bili_extras.dart';
import '../theme.dart';
import '../utils/navigation.dart';
import '../pages/login_page.dart';
import 'gradient_button.dart';
import 'part_picker_sheet.dart';

/// 把 B 站账号的某个收藏夹整夹导入成一个歌单。
Future<void> showFavImportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => const _FavImportSheet(),
  );
}

class _FavImportSheet extends StatefulWidget {
  const _FavImportSheet();

  @override
  State<_FavImportSheet> createState() => _FavImportSheetState();
}

class _FavImportSheetState extends State<_FavImportSheet> {
  List<FavFolder> _folders = <FavFolder>[];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final scope = AppScope.of(context);
    if (!scope.auth.isLogin) {
      setState(() {
        _loading = false;
        _error = 'login';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final folders = await scope.api.favFolders();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('BiliException: ', '');
      });
    }
  }

  Future<void> _import(FavFolder folder) async {
    if (_busy) return;
    setState(() => _busy = true);

    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = ValueNotifier<String>('正在读取收藏夹…');
    var cancelled = false;

    // 和搜索页那层遮罩一个道理：出口只留一个，中途 return 也不会把它挂在栈上
    var dialogOpen = true;
    void closeDialog() {
      if (!dialogOpen) return;
      dialogOpen = false;
      if (navigator.mounted) navigator.pop();
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: Dialog(
          backgroundColor: AppColors.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ValueListenableBuilder<String>(
                  valueListenable: progress,
                  builder: (context, value, _) => Text(
                    value,
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(height: 1.6),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => cancelled = true,
                  child: Text(
                    '取消',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    var imported = 0;
    var skipped = 0;
    try {
      final playlist = await scope.playlists.create(folder.title);
      final ids = <String>[];
      var page = 1;
      var hasMore = true;

      while (hasMore && page <= 10 && !cancelled) {
        final (items, more) = await scope.api.favItems(folder.id, page: page);
        hasMore = more;
        page++;
        if (items.isEmpty) break;

        for (final item in items) {
          if (cancelled) break;
          progress.value = '正在导入 $imported 首…\n${item.title}';
          try {
            final detail = await scope.api.resolve(item.bvid);
            var tracks = detail.toTracks();
            if (tracks.isEmpty) {
              skipped++;
              continue;
            }

            // 多 P 视频当场让用户挑：选哪几 P、跳过，都不打断后面的批量导入。
            // 用 rootNavigator 保证浮在进度弹窗上面。
            if (detail.parts.length > 1) {
              if (cancelled || !mounted) break;
              progress.value = '这个视频有 ${detail.parts.length} 个分P，挑一下…\n${item.title}';
              final result = await showPartPicker(
                context,
                detail: detail,
                autoCache: false,
                allowSkip: true,
              );
              if (result == null) {
                cancelled = true;
                break;
              }
              if (result.skipped || result.isEmpty) {
                skipped++;
                continue;
              }
              tracks = tracks
                  .where((t) => result.cids.contains(t.cid))
                  .toList();
            }

            await scope.library.putAll(tracks);
            ids.addAll(tracks.map((t) => t.id));
            imported += tracks.length;
          } catch (_) {
            // 单个视频失效不影响整夹导入
            skipped++;
          }
        }
      }

      if (ids.isNotEmpty) {
        await scope.playlists.addTracks(playlist.id, ids);
      } else {
        await scope.playlists.remove(playlist.id);
      }
      if (!mounted) return;
      closeDialog();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ids.isEmpty
                ? '一条都没导入成功，可能收藏夹是空的'
                : '已导入 $imported 首到歌单《${folder.title}》'
                      '${skipped > 0 ? '，$skipped 首跳过' : ''}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('导入失败：${e.toString()}')));
    } finally {
      // 不管导入成没成、页面还在不在，遮罩都得下去
      closeDialog();
      progress.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.62;
    return SizedBox(
      height: height,
      child: Column(
        children: <Widget>[
          const SheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
            child: Row(
              children: <Widget>[
                Text('导入收藏夹', style: AppText.sectionTitle),
                const Spacer(),
                Text('每夹最多 200 条', style: AppText.caption),
              ],
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: AppColors.accent,
          ),
        ),
      );
    }
    if (_error == 'login') {
      return _tip(
        '需要先登录 B 站账号，\n才能读取你的收藏夹',
        action: '去登录',
        onAction: () async {
          await openPage(context, const LoginPage());
          if (mounted) _load();
        },
      );
    }
    if (_error != null) {
      return _tip(_error!, action: '重试', onAction: _load);
    }
    if (_folders.isEmpty) {
      return _tip('这个账号还没有收藏夹');
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
      itemCount: _folders.length,
      itemBuilder: (context, index) {
        final folder = _folders[index];
        return ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          leading: CircleAvatar(
            backgroundColor: AppColors.accent.withValues(alpha: 0.14),
            child: Icon(
              Icons.folder_rounded,
              size: 19,
              color: AppColors.accent,
            ),
          ),
          title: Text(
            folder.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.trackTitle,
          ),
          subtitle: Text('${folder.count} 个视频', style: AppText.caption),
          trailing: Icon(
            Icons.download_rounded,
            size: 19,
            color: AppColors.textSecondary,
          ),
          onTap: _busy ? null : () => _import(folder),
        );
      },
    );
  }

  Widget _tip(String text, {String? action, VoidCallback? onAction}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.folder_open_rounded,
              size: 40,
              color: AppColors.textSecondary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(height: 1.6),
            ),
            if (action != null) ...<Widget>[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.line),
                  foregroundColor: AppColors.textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: Text(action),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
