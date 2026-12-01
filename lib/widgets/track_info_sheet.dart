import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models/audio_quality.dart';
import '../models/track.dart';
import '../theme.dart';
import '../utils/format.dart';
import 'gradient_button.dart';
import 'quality_sheet.dart';

/// 曲目详情面板：完整标题、UP 主、时长、音质、缓存状态、BV 号。
///
/// 入口在音频库的三点菜单里（播放页点标题现在是看简介）。
/// 重命名不放在这里——菜单里已经有一个了，两处重复只会让人犹豫点哪个。
void showTrackInfoSheet(
  BuildContext context,
  AppScope scope,
  Track track,
) {
  HapticFeedback.selectionClick();
  final messenger = ScaffoldMessenger.of(context);

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Center(child: SheetHandle()),
                Text(
                  track.displayTitle,
                  style: AppText.playerTitle.copyWith(
                    fontSize: 19,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 14),
                _InfoRow(label: 'UP 主', value: track.author),
                _InfoRow(label: '时长', value: track.durationText),
                _InfoRow(
                  label: '音质',
                  value: track.isCached
                      ? bitrateText(track.fileSize, track.duration)
                      : '还没缓存',
                  trailing: Icons.expand_more_rounded,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    // 等详情面板收完再弹音质，两个 sheet 叠在一起会闪
                    await Future<void>.delayed(
                      const Duration(milliseconds: 180),
                    );
                    if (!context.mounted) return;
                    showQualitySheet(
                      context,
                      api: scope.api,
                      current: AudioQuality.fromAudioId(track.audioId),
                      bvid: track.bvid,
                      cid: track.cid,
                      seconds: track.duration,
                      onPick: (quality) =>
                          scope.player.switchQuality(quality),
                    );
                  },
                ),
                _InfoRow(
                  label: '状态',
                  value: track.isCached
                      ? '已缓存 · ${formatBytes(track.fileSize)}'
                      : '还没缓存到本地',
                ),
                _InfoRow(
                  label: 'BV 号',
                  value: track.bvid,
                  trailing: Icons.copy_rounded,
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: track.bvid));
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('BV 号已复制'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 详情面板里的一行「标签 — 值」
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: <Widget>[
            SizedBox(width: 62, child: Text(label, style: AppText.caption)),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.trackTitle.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 6),
              Icon(trailing, size: 16, color: AppColors.textSecondary),
            ],
          ],
        ),
      ),
    );
  }
}
