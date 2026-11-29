import 'package:material_ui/material_ui.dart';

import '../models/track.dart';
import '../theme.dart';

/// 重命名弹窗。返回用户输入的名字；null 表示取消，空串表示恢复自动名字。
Future<String?> showRenameDialog(BuildContext context, Track track) {
  final controller = TextEditingController(text: track.displayTitle)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: track.displayTitle.length,
    );

  return showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('重命名', style: AppText.sectionTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 60,
              onChanged: (_) => setDialogState(() {}),
              style: AppText.trackTitle.copyWith(height: 1.4),
              decoration: InputDecoration(
                counterText: '',
                hintText: '空着保存就是恢复自动名字',
                hintStyle: AppText.caption.copyWith(
                  color: AppColors.textSecondary.withValues(alpha: 0.6),
                ),
                border: UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColors.line),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColors.accent),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Text(
                  '${controller.text.length}/60',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary.withValues(alpha: 0.7),
                  ),
                ),
                const Spacer(),
                if (controller.text != track.displayTitle)
                  TextButton(
                    onPressed: () {
                      controller.text = track.displayTitle;
                      controller.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: track.displayTitle.length,
                      );
                      setDialogState(() {});
                    },
                    child: const Text('改回现在这个'),
                  ),
              ],
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
