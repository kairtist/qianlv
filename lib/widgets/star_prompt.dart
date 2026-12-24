import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../data/app_settings.dart';
import '../theme.dart';
import '../utils/browser.dart';

/// 现在该不该弹求 star 的小窗。
///
/// 规则：装好第 2 天起、累计打开 3 次（含这次）、没点过 star、
/// 还没拒绝满 3 次、距上次拒绝满 48 小时。
bool shouldPromptStar(AppSettings settings, {DateTime? now}) {
  if (settings.starDone) return false;
  if (settings.starRejectCount >= 3) return false;
  final first = settings.firstOpenAt;
  if (first == null) return false;
  final t = now ?? DateTime.now();
  if (t.difference(first) < const Duration(days: 2)) return false;
  if (settings.openCount < 3) return false;
  final last = settings.starLastRejectAt;
  if (last != null && t.difference(last) < const Duration(days: 2)) {
    return false;
  }
  return true;
}

/// 弹出小窗。
///
/// 点「给你给你」→ 打开 GitHub 仓库，并记成答应了（以后不再弹）。
/// 点「就不给」或者点外面关掉 → 记一次拒绝，48 小时后才可能再来。
Future<void> showStarPrompt(BuildContext context, AppSettings settings) async {
  final accepted = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => const _StarDialog(),
  );
  if (accepted == true) {
    await settings.acceptStar();
    await openUrl(AppInfo.repoUrl);
  } else {
    // 点外面关掉也算「就不给」，不然点外面就能白嫖一次安静
    await settings.rejectStar();
  }
}

class _StarDialog extends StatelessWidget {
  const _StarDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 30),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '我要star！( ｰ̀дｰ́ )',
                textAlign: TextAlign.center,
                style: AppText.sectionTitle.copyWith(
                  fontSize: 19,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '千律一直免费，代码都在 GitHub 上。\n点颗星，就是最便宜的喜欢了。',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(fontSize: 12.5, height: 1.6),
              ),
              const SizedBox(height: 20),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(42),
                        foregroundColor: AppColors.textSecondary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('就不给'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(42),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      child: const Text('给你给你'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
