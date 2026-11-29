import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../theme.dart';
import 'gradient_button.dart';

/// 收藏到歌单的胶囊多选弹层。
///
/// 交互取自洛雪音乐：点一下胶囊就立刻加入/移除，不需要再点确定。
/// 一首歌可以同时待在多个歌单里。
Future<void> showPlaylistPicker(
  BuildContext context, {
  required List<String> trackIds,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _PlaylistPickerSheet(trackIds: trackIds),
  );
}

class _PlaylistPickerSheet extends StatefulWidget {
  final List<String> trackIds;

  const _PlaylistPickerSheet({required this.trackIds});

  @override
  State<_PlaylistPickerSheet> createState() => _PlaylistPickerSheetState();
}

class _PlaylistPickerSheetState extends State<_PlaylistPickerSheet> {
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);

    return ListenableBuilder(
      listenable: scope.playlists,
      builder: (context, _) {
        final playlists = scope.playlists.all;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Center(child: SheetHandle()),
                const SizedBox(height: 8),
                Text(
                  widget.trackIds.length > 1
                      ? '收藏 ${widget.trackIds.length} 首到歌单'
                      : '收藏到歌单',
                  style: AppText.sectionTitle,
                ),
                const SizedBox(height: 4),
                Text('可以多选，点一下就生效', style: AppText.caption),
                const SizedBox(height: 16),
                if (playlists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text('还没有歌单，先新建一个', style: AppText.caption),
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: playlists.map((p) {
                      // 选中态：这批曲目全部已在该歌单里
                      final selected = widget.trackIds.every(
                        (id) => p.trackIds.contains(id),
                      );
                      return _Chip(
                        label: p.name,
                        count: p.length,
                        selected: selected,
                        onTap: () async {
                          if (selected) {
                            for (final id in widget.trackIds) {
                              await scope.playlists.removeTrack(p.id, id);
                            }
                          } else {
                            await scope.playlists.addTracks(
                              p.id,
                              widget.trackIds,
                            );
                          }
                        },
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 18),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final name = await _askName(context);
                    if (name == null) return;
                    final created = await scope.playlists.create(name);
                    await scope.playlists.addTracks(
                      created.id,
                      widget.trackIds,
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.add_rounded,
                          size: 19,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '新建歌单',
                          style: AppText.trackTitle.copyWith(
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _Chip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.65)
                : AppColors.line,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (selected) ...<Widget>[
              Icon(Icons.check_rounded, size: 14, color: AppColors.accent),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: AppText.trackTitle.copyWith(
                fontSize: 13.5,
                color: selected ? AppColors.accent : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: AppText.caption.copyWith(
                color: selected
                    ? AppColors.accent.withValues(alpha: 0.8)
                    : AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 新建 / 重命名歌单的输入框
Future<String?> _askName(BuildContext context, {String? initial}) {
  final controller = TextEditingController(text: initial ?? '');
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(
        initial == null ? '新建歌单' : '重命名歌单',
        style: AppText.sectionTitle,
      ),
      content: TextField(
        controller: controller,
        autofocus: true,
        style: AppText.trackTitle,
        cursorColor: AppColors.accent,
        decoration: InputDecoration(
          hintText: '歌单名称',
          hintStyle: AppText.caption,
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: AppColors.line),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: AppColors.accent),
          ),
        ),
        onSubmitted: (v) => Navigator.pop(dialogContext, v),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, controller.text),
          child: Text('确定', style: TextStyle(color: AppColors.accent)),
        ),
      ],
    ),
  );
}

/// 供歌单页复用的命名弹窗
Future<String?> askPlaylistName(BuildContext context, {String? initial}) =>
    _askName(context, initial: initial);
