import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../data/update_checker.dart';
import '../theme.dart';

/// 把「当前版本之后每一版改了什么」排成一列。
///
/// 跨版本更新时这里会有好几条——从 1.4.0 跳到 1.4.6，用户需要知道
/// 中间五版分别动了什么，而不是只看到最新那一句。
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView({
    super.key,
    required this.notes,
    this.maxHeight = 260,
  });

  final List<ReleaseNote> notes;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) {
      return Text(
        '这次更新没有留下说明。',
        style: AppText.caption.copyWith(
          fontSize: 12.5,
          color: AppColors.textSecondary.withValues(alpha: 0.8),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (var i = 0; i < notes.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // 版本号做成一列，右边正文左对齐，多条的时候像一张小表
                  SizedBox(
                    width: 52,
                    child: Text(
                      notes[i].version,
                      style: AppText.caption.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                        height: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      notes[i].body.isEmpty ? '（无说明）' : notes[i].body,
                      style: AppText.caption.copyWith(
                        fontSize: 12.5,
                        height: 1.6,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum UpdateChoice { download, later, ignore }

/// 启动时问一句「要不要更新」。
///
/// 三个出口的区别：
/// - 下载：进下载面板
/// - 继续用当前版本：这次不问，下次启动还会问
/// - 忽略此版本：这个版本号以后不再提，直到出现更高版本
Future<UpdateChoice?> showUpdatePrompt(
  BuildContext context, {
  required UpdateChecker checker,
}) async {
  final latest = checker.latest;
  if (latest == null) return null;

  return showDialog<UpdateChoice>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  '新版 $latest',
                  style: AppText.pageTitle.copyWith(fontSize: 19),
                ),
                const SizedBox(width: 8),
                Text(
                  '当前 ${AppInfo.version}',
                  style: AppText.caption.copyWith(
                    fontSize: 11.5,
                    color: AppColors.textSecondary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ReleaseNotesView(notes: checker.notes, maxHeight: 240),
            const SizedBox(height: 18),
            _PrimaryButton(
              label: '下载并安装',
              onTap: () => Navigator.pop(ctx, UpdateChoice.download),
            ),
            const SizedBox(height: 8),
            _GhostButton(
              label: '继续用当前版本',
              onTap: () => Navigator.pop(ctx, UpdateChoice.later),
            ),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(ctx, UpdateChoice.ignore),
                child: Text(
                  '忽略 $latest',
                  style: AppText.caption.copyWith(
                    fontSize: 12.5,
                    color: AppColors.textSecondary.withValues(alpha: 0.65),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(23),
        ),
        child: Text(
          label,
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

class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(23),
          border: Border.all(color: AppColors.line),
        ),
        child: Text(
          label,
          style: AppText.trackTitle.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
