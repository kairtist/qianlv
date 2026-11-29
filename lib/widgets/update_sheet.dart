import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../data/update_checker.dart';
import '../data/update_downloader.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/installer.dart';

/// 应用内更新面板。
///
/// 点「立即更新」就在面板里下载，下完直接调系统安装器，全程不跳浏览器。
/// 直连和三个镜像会自动挑一个快的，卡住就换下家。
Future<void> showUpdateSheet(
  BuildContext context, {
  required UpdateChecker checker,
  required UpdateDownloader downloader,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    isDismissible: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _UpdateSheet(checker: checker, downloader: downloader),
  );
}

enum _Stage { idle, preparing, downloading, installing, done }

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet({required this.checker, required this.downloader});

  final UpdateChecker checker;
  final UpdateDownloader downloader;

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  _Stage _stage = _Stage.idle;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 面板关掉时把下载器状态清干净，不然下次打开还挂着上一次的进度
    widget.downloader.reset();
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _stage = _Stage.preparing;
    });

    // 启动时缓存命中只存了版本号，没有 apk 直链，这里补查一次
    if (widget.checker.apkUrl == null) {
      await widget.checker.check(silent: true);
    }
    final url = widget.checker.apkUrl;
    if (url == null || url.isEmpty) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.idle;
        _error = '拿不到安装包地址，去 GitHub 页面下载吧';
      });
      return;
    }

    if (!mounted) return;
    setState(() => _stage = _Stage.downloading);

    final path = await widget.downloader.download(
      url: url,
      fileName: widget.checker.apkName,
    );
    if (!mounted) return;

    if (path == null) {
      setState(() {
        _stage = _Stage.idle;
        _error = widget.downloader.error ?? '下载失败';
      });
      return;
    }

    setState(() => _stage = _Stage.installing);
    final failure = await installApk(path);
    if (!mounted) return;

    if (failure == null) {
      setState(() => _stage = _Stage.done);
      // 安装界面已经盖在上面了，面板没必要留着
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted) Navigator.of(context).maybePop();
    } else {
      setState(() {
        _stage = _Stage.idle;
        _error = failure;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 34,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  '更新到 ${widget.checker.latest ?? ''}',
                  style: AppText.pageTitle.copyWith(fontSize: 20),
                ),
                const SizedBox(width: 10),
                Text(
                  '当前 ${AppInfo.version}',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '安装包直接从 GitHub 下载，约 20MB。下载完会调起系统的安装界面，'
              '确认那一下还是由你来点。',
              style: AppText.caption.copyWith(
                fontSize: 12.5,
                height: 1.7,
                color: AppColors.textSecondary.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 20),
            ListenableBuilder(
              listenable: widget.downloader,
              builder: (context, _) => _body(),
            ),
            const SizedBox(height: 20),
            _actionButton(),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final dl = widget.downloader;
    if (_stage == _Stage.downloading) {
      final pct = (dl.progress * 100).clamp(0, 100).toStringAsFixed(0);
      final sizeText = dl.total > 0
          ? '${formatBytes(dl.received)} / ${formatBytes(dl.total)}'
          : formatBytes(dl.received);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: dl.total > 0 ? dl.progress : null,
              minHeight: 6,
              backgroundColor: AppColors.line,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${dl.source ?? '正在连接'} · $sizeText',
                  style: AppText.caption.copyWith(
                    fontSize: 12,
                    color: AppColors.textSecondary.withValues(alpha: 0.8),
                  ),
                ),
              ),
              Text(
                dl.total > 0 ? '$pct%' : '',
                style: AppText.caption.copyWith(
                  fontSize: 12,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (_stage == _Stage.preparing) {
      return Text(
        '正在选一个快的下载源…',
        style: AppText.caption.copyWith(color: AppColors.textSecondary),
      );
    }

    if (_stage == _Stage.installing) {
      return Text(
        '正在打开安装界面…',
        style: AppText.caption.copyWith(color: AppColors.accent),
      );
    }

    if (_stage == _Stage.done) {
      return Text(
        '安装界面已打开，按提示操作就行。',
        style: AppText.caption.copyWith(color: AppColors.accent),
      );
    }

    if (_error != null) {
      return Text(
        _error!,
        style: AppText.caption.copyWith(
          fontSize: 12.5,
          height: 1.7,
          color: const Color(0xFFFF6B6B),
        ),
      );
    }

    return Text(
      '签名和当前版本一致，装上是覆盖升级，缓存的歌和歌单都还在。',
      style: AppText.caption.copyWith(
        fontSize: 12.5,
        height: 1.7,
        color: AppColors.textSecondary.withValues(alpha: 0.8),
      ),
    );
  }

  Widget _actionButton() {
    final busy = _stage == _Stage.downloading ||
        _stage == _Stage.preparing ||
        _stage == _Stage.installing;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy || _stage == _Stage.done ? null : _start,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: busy ? AppColors.accent.withValues(alpha: 0.4) : AppColors.accent,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          switch (_stage) {
            _Stage.downloading => '正在下载…',
            _Stage.preparing => '准备中…',
            _Stage.installing => '正在安装…',
            _Stage.done => '已打开安装界面',
            _Stage.idle => _error == null ? '立即更新' : '重试',
          },
          style: AppText.trackTitle.copyWith(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
