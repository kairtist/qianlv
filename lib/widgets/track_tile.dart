import 'package:material_ui/material_ui.dart';

import '../models/track.dart';
import '../theme.dart';
import 'cover_image.dart';

class TrackTile extends StatelessWidget {
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final double downloadProgress;
  final bool isDownloading;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMore;

  /// null 表示不在多选模式；非 null 时右侧显示勾选圈
  final bool? selected;

  /// 紧凑模式：行更矮，封面更小
  final bool compact;

  /// 行尾附加件（拖拽手柄），放在三点右边贴着边
  final Widget? trailing;

  const TrackTile({
    super.key,
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.downloadProgress,
    required this.isDownloading,
    required this.onTap,
    this.onLongPress,
    this.onMore,
    this.selected,
    this.compact = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 1 : 3),
      child: Material(
        color: isCurrent
            ? AppColors.accent.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.all(compact ? 5 : 8),
            child: Row(
              children: <Widget>[
                Stack(
                  children: <Widget>[
                    CoverImage(
                      url: track.cover,
                      size: compact ? 44 : 54,
                      radius: compact ? 11 : 14,
                    ),
                    if (isCurrent && isPlaying)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.graphic_eq_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          if (track.isMultiPart) ...<Widget>[
                            _partBadge(),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              track.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.trackTitle.copyWith(
                                fontSize: compact ? 14 : 15,
                                color: isCurrent
                                    ? AppColors.accent
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              track.displaySubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.caption,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 2,
                            height: 2,
                            decoration: BoxDecoration(
                              color: AppColors.textSecondary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isDownloading
                                ? '缓存中 ${(downloadProgress * 100).round()}%'
                                : track.durationText,
                            style: AppText.caption.copyWith(
                              color: isDownloading
                                  ? AppColors.accent
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                if (selected != null)
                  Icon(
                    selected!
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: selected!
                        ? AppColors.accent
                        : AppColors.textSecondary.withValues(alpha: 0.6),
                  )
                else ...<Widget>[
                  _status(),
                  if (onMore != null)
                    SizedBox(
                      width: 32,
                      height: 34,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        iconSize: 19,
                        splashRadius: 17,
                        tooltip: '更多',
                        icon: Icon(
                          Icons.more_vert_rounded,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: onMore,
                      ),
                    ),
                  ?trailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _partBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'P${track.partIndex}',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: AppColors.accent,
        ),
      ),
    );
  }

  Widget _status() {
    // 缓存与否不再单独展示：播放即缓存，几乎每首都是已缓存，
    // 留个图标只是噪音。只在下正在下 / 下载失败时给个提示。
    if (!isDownloading && track.status != TrackStatus.failed) {
      return const SizedBox.shrink();
    }
    if (isDownloading) {
      return SizedBox(
        width: 24,
        height: 24,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            CircularProgressIndicator(
              value: downloadProgress == 0 ? null : downloadProgress,
              strokeWidth: 2,
              backgroundColor: AppColors.line,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
            ),
            Icon(
              Icons.arrow_downward_rounded,
              size: 11,
              color: AppColors.accent,
            ),
          ],
        ),
      );
    }
    return Icon(
      Icons.error_outline_rounded,
      size: 18,
      color: AppColors.textSecondary,
    );
  }
}
