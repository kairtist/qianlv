import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../data/update_checker.dart';
import '../data/update_downloader.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/installer.dart';
import 'update_prompt.dart';

/// 应用内更新面板。
///
/// 点「下载」就在面板里下载，下完由原生决定怎么装：在前台直接弹安装器，
/// 在后台发一条可点的通知。全程不跳浏览器。
///
/// 面板可以随手关掉——下载不会停，通知栏那条进度会一直跟着，
/// 点它就能回到这个面板。
Future<void> showUpdateSheet(
  BuildContext context, {
  required UpdateChecker checker,
  required UpdateDownloader downloader,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    isDismissible: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _UpdateSheet(checker: checker, downloader: downloader),
  );
}

enum _Stage { idle, preparing, downloading, done }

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
  String? _apkPath;

  @override
  void initState() {
    super.initState();
    // 从通知栏点回来时下载可能还在跑，直接接着显示进度，别重置
    if (widget.downloader.downloading) {
      _stage = _Stage.downloading;
    } else {
      widget.downloader.reset();
    }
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
      version: widget.checker.latest ?? '',
    );
    if (!mounted) return;

    if (path == null) {
      setState(() {
        _stage = _Stage.idle;
        _error = widget.downloader.error ?? '下载失败';
      });
      return;
    }

    // 面板故意留着不关：原生那边前台会直接把安装器拉起来，后台则退化成
    // 一条通知。两种都不一定成功（ROM 拦安装器、纯净模式、权限被撤），
    // 自动关掉会让人以为「点了没反应」，所以留一个手动重试的按钮。
    setState(() {
      _stage = _Stage.done;
      _apkPath = path;
    });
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
            const SizedBox(height: 14),
            // 跨版本更新时这里会把中间每一版都列出来
            ReleaseNotesView(notes: widget.checker.notes),
            const SizedBox(height: 18),
            ListenableBuilder(
              listenable: widget.downloader,
              builder: (context, _) => _body(),
            ),
            const SizedBox(height: 18),
            _actionButton(),
            // 装不上的时候得有一条退路：把包扔掉重下一遍。
            // 不扔的话下次会直接复用同一个文件，永远卡在这儿。
            if (_stage == _Stage.done)
              Center(
                child: TextButton(
                  onPressed: _redownload,
                  child: Text(
                    '装不上？重新下载一遍',
                    style: AppText.caption.copyWith(
                      fontSize: 12.5,
                      color: AppColors.textSecondary.withValues(alpha: 0.75),
                    ),
                  ),
                ),
              ),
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
          const SizedBox(height: 6),
          Text(
            '可以关掉这一页，通知栏会接着显示进度',
            style: AppText.caption.copyWith(
              fontSize: 11.5,
              color: AppColors.textSecondary.withValues(alpha: 0.55),
            ),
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

    if (_stage == _Stage.done) {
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
        '安装包已经下好了，点下面的按钮叫出系统安装器。'
        '要是没反应，多半是系统把安装拦了，去设置里允许千律安装应用再试。',
        style: AppText.caption.copyWith(
          fontSize: 12.5,
          height: 1.7,
          color: AppColors.accent,
        ),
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
      '约 20MB，断了下一次会接着下，不会从头来。'
      '签名和当前版本一致，装上是覆盖升级，缓存的歌和歌单都还在。',
      style: AppText.caption.copyWith(
        fontSize: 12.5,
        height: 1.7,
        color: AppColors.textSecondary.withValues(alpha: 0.8),
      ),
    );
  }

  /// 把下好的包丢掉重来。
  Future<void> _redownload() async {
    final path = _apkPath;
    if (path != null) await widget.downloader.discard(path);
    if (!mounted) return;
    setState(() {
      _apkPath = null;
      _error = null;
      _stage = _Stage.idle;
    });
    await _start();
  }

  /// 手动叫一次安装器。自动拉起失败时这里是唯一的重试入口。
  Future<void> _install() async {
    final path = _apkPath;
    if (path == null) return;
    final err = await installApk(path);
    if (!mounted || err == null) return;
    setState(() => _error = err);
  }

  Widget _actionButton() {
    final busy = _stage == _Stage.downloading || _stage == _Stage.preparing;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : (_stage == _Stage.done ? _install : _start),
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
            _Stage.done => '打开安装界面',
            _Stage.idle => _error == null ? '下载并安装' : '重试',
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
