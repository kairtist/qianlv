import 'package:material_ui/material_ui.dart';

import '../data/announce_store.dart';
import '../theme.dart';
import '../utils/browser.dart';

/// 首页顶部那条公告。
///
/// 只显示标题 + 正文（最多两行）；有链接就整条可点，右上角一个小叉关掉。
/// 关掉之后这个 id 会被记住，不会再冒出来。
class AnnounceBanner extends StatelessWidget {
  const AnnounceBanner({
    super.key,
    required this.announce,
    required this.onDismiss,
  });

  final Announce announce;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final hasLink = announce.link.isNotEmpty;
    final title = announce.title;
    final body = announce.body;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: AppColors.accent.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: hasLink
              ? () {
                  openUrl(announce.link);
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.campaign_rounded,
                    size: 18,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (title.isNotEmpty)
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.trackTitle.copyWith(fontSize: 13.5),
                        ),
                      if (title.isNotEmpty && body.isNotEmpty)
                        const SizedBox(height: 3),
                      if (body.isNotEmpty)
                        Text(
                          body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            fontSize: 11.5,
                            height: 1.45,
                          ),
                        ),
                      if (hasLink) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          '点这里看看 →',
                          style: AppText.caption.copyWith(
                            fontSize: 11,
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(
                  width: 34,
                  height: 34,
                  child: IconButton(
                    onPressed: onDismiss,
                    tooltip: '关闭公告',
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 17,
                      color: AppColors.textSecondary.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
