import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models/track.dart';
import '../theme.dart';
import '../widgets/gradient_button.dart';

const MethodChannel _exportChannel = MethodChannel('cn.yokawa.biyin/export');

/// 去掉文件名里不能用的字符，并限制长度
String _safeFileName(String raw) {
  var name = raw
      .replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (name.length > 70) name = name.substring(0, 70).trim();
  if (name.isEmpty) name = '未命名';
  return name;
}

/// 弹系统文件夹选择器。返回 null 表示用户取消了。
Future<String?> _pickFolder(ScaffoldMessengerState messenger) async {
  try {
    return await _exportChannel.invokeMethod<String>('pickFolder');
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('打开文件夹失败：$e')));
    return null;
  }
}

/// 选导出格式。返回 'm4a' / 'flac'（原样复制）或 'mp3'（转码），取消返回 null。
///
/// [flac] 为 true 时源文件就是无损 FLAC：这时候不提供 M4A 选项，
/// 因为把 FLAC 塞进 m4a 容器要么不合法、要么得转码，转完就不是无损了。
Future<String?> _pickFormat(BuildContext context, {bool flac = false}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Center(child: SheetHandle()),
              Text('导出格式', style: AppText.sectionTitle),
              const SizedBox(height: 4),
              Text(
                flac ? '这是无损那一档，复制出去还是 FLAC' : '两种都是 192k，区别只在容器',
                style: AppText.caption,
              ),
              const SizedBox(height: 10),
              _FormatTile(
                title: flac ? 'FLAC' : 'M4A',
                badge: '原样复制',
                sub: flac
                    ? '无损原样复制，一个字节都不动'
                    : 'B 站源本来就是 AAC，直接复制，快、无损',
                onTap: () => Navigator.pop(sheetContext, flac ? 'flac' : 'm4a'),
              ),
              _FormatTile(
                title: 'MP3',
                badge: '兼容最好',
                sub: '转码要几秒，老车机、老播放器都认',
                onTap: () => Navigator.pop(sheetContext, 'mp3'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 封面如果已经在图片缓存里，就把本地路径给 Java 层嵌进 ID3。
/// 没有就算了，不为了一个封面去临时下载。
Future<String?> _coverPathFor(Track track) async {
  if (track.cover.isEmpty) return null;
  try {
    final info = await DefaultCacheManager().getFileFromCache(track.cover);
    return info?.file.path;
  } catch (_) {
    return null;
  }
}

/// 导出单首（长按菜单里用）
Future<void> showExportSingle(BuildContext context, Track track) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);

  if (!track.isCached) {
    messenger.showSnackBar(const SnackBar(content: Text('这首歌还没缓存，先播一遍或点一下下载')));
    return;
  }
  final file = scope.downloads.fileOf(track);
  if (!file.existsSync()) {
    messenger.showSnackBar(const SnackBar(content: Text('本地文件不见了，重新下载一次')));
    return;
  }

  final isFlacSource = file.path.toLowerCase().endsWith('.flac');
  final format = await _pickFormat(context, flac: isFlacSource);
  if (format == null) return;

  final tree = await _pickFolder(messenger);
  if (tree == null || tree.isEmpty) return;

  final name = _safeFileName(track.exportName);

  if (format != 'mp3') {
    try {
      await _exportChannel.invokeMethod<String>('copyFile', {
        'treeUri': tree,
        'path': file.path,
        'name': '$name.${format == 'flac' ? 'flac' : 'm4a'}',
      });
      messenger.showSnackBar(SnackBar(content: Text('已导出「$name」到所选文件夹')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
    return;
  }

  // mp3 要转码，给个转圈，别让人以为卡死了
  if (!context.mounted) return;
  unawaited(_showBusyDialog(context, '正在转码成 MP3…', track.displayTitle));
  try {
    final cover = await _coverPathFor(track);
    await _exportChannel.invokeMethod<String>('exportMp3', {
      'treeUri': tree,
      'path': file.path,
      'name': '$name.mp3',
      'title': track.mediaTitle,
      'artist': track.author,
      'coverPath': ?cover,
    });
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    messenger.showSnackBar(SnackBar(content: Text('已导出「$name.mp3」到所选文件夹')));
  } catch (e) {
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    messenger.showSnackBar(SnackBar(content: Text('转码失败：$e')));
  }
}

/// 导出全部已缓存的歌到用户选的文件夹（SAF，不需要存储权限）。
Future<void> showExportFlow(BuildContext context) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final tracks = scope.library.cached;

  if (tracks.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('还没有缓存的歌，先播一首试试')));
    return;
  }

  final format = await _pickFormat(context);
  if (format == null) return;

  final tree = await _pickFolder(messenger);
  if (tree == null || tree.isEmpty) return;
  if (!context.mounted) return;

  final isMp3 = format == 'mp3';
  final done = ValueNotifier<int>(0);
  final current = ValueNotifier<String>('');
  var cancelled = false;

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ValueListenableBuilder<int>(
                valueListenable: done,
                builder: (context, value, _) => Text(
                  '${isMp3 ? '正在转码' : '正在导出'} $value / ${tracks.length}',
                  style: AppText.sectionTitle,
                ),
              ),
              const SizedBox(height: 8),
              ValueListenableBuilder<String>(
                valueListenable: current,
                builder: (context, value, _) => Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption,
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => cancelled = true,
                child: Text(
                  '停止',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  var ok = 0;
  var failed = 0;
  try {
    for (final track in tracks) {
      if (cancelled) break;
      current.value = track.displayTitle;
      final file = scope.downloads.fileOf(track);
      if (!file.existsSync()) {
        failed++;
        done.value = ok + failed;
        continue;
      }
      final name = _safeFileName(track.exportName);
      try {
        if (isMp3) {
          final cover = await _coverPathFor(track);
          await _exportChannel.invokeMethod<String>('exportMp3', {
            'treeUri': tree,
            'path': file.path,
            'name': '$name.mp3',
            'title': track.mediaTitle,
            'artist': track.author,
            'coverPath': ?cover,
          });
        } else {
          final String ext = file.path.toLowerCase().endsWith('.flac')
              ? 'flac'
              : 'm4a';
          await _exportChannel.invokeMethod<String>('copyFile', {
            'treeUri': tree,
            'path': file.path,
            'name': '$name.$ext',
          });
        }
        ok++;
      } catch (_) {
        failed++;
      }
      done.value = ok + failed;
    }
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failed == 0 ? '已导出 $ok 首到所选文件夹' : '已导出 $ok 首，$failed 首失败',
        ),
      ),
    );
  } finally {
    done.dispose();
    current.dispose();
  }
}

Future<void> _showBusyDialog(BuildContext context, String title, String sub) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'busy',
    barrierColor: Colors.black.withValues(alpha: 0.4),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, animation, secondary) {
      return Center(
        child: Dialog(
          backgroundColor: AppColors.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
                  ),
                ),
                const SizedBox(height: 16),
                Text(title, style: AppText.sectionTitle),
                const SizedBox(height: 6),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _FormatTile extends StatelessWidget {
  final String title;
  final String badge;
  final String sub;
  final VoidCallback onTap;

  const _FormatTile({
    required this.title,
    required this.badge,
    required this.sub,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(title, style: AppText.trackTitle),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AppColors.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(sub, style: AppText.caption),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textSecondary.withValues(alpha: 0.6),
            ),
          ],
        ),
      ),
    );
  }
}
