import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../theme.dart';
import '../utils/browser.dart';

/// 关于软件。从「设置 → 关于」进入。
///
/// 排版刻意学那些老实的小工具：不写小标题，一段一件事，读完就到底。
/// 更新检查统一放在设置页，这里只留一个仓库地址。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 17),
          color: AppColors.textSecondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('关于软件', style: AppText.pageTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
        children: <Widget>[
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: AppColors.isLight ? 0.12 : 0.35,
                    ),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Image.asset(
                  'assets/about_icon.webp',
                  width: 84,
                  height: 84,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              AppInfo.name,
              style: AppText.pageTitle.copyWith(fontSize: 22),
            ),
          ),
          const SizedBox(height: 5),
          Center(
            child: Text(
              AppInfo.version,
              style: AppText.caption.copyWith(
                letterSpacing: 0.4,
                color: AppColors.textSecondary.withValues(alpha: 0.7),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              '今天也要快乐的听歌(♡>ω<)/♥',
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(
                fontSize: 12.5,
                height: 1.6,
                letterSpacing: 0.3,
                color: AppColors.accent.withValues(alpha: 0.9),
              ),
            ),
          ),
          const SizedBox(height: 34),

          const _Para('完全免费，没有广告，也不收集任何信息。'),
          const _Para('B 站音频的本地播放器。粘个链接就能存下来，存完断网也能放。'),
          const _Para('音质有 192k、132k、64k 三档，想带走可以导出 MP3。'),
          const _Para('缓存、封面、歌单都存在手机里，不上传，卸载就一起删了。'),
          const _Para(
            '这个应用不含任何音频，只是把你自己账号里的声音存到本地。'
            '开发者没有服务器，拿不到你的缓存、歌单和登录信息。',
          ),
          const _Para('自己听就好，别拿去卖，别二次分发。内容版权归原 UP 主和哔哩哔哩。'),

          // 最后这段刻意换成正式措辞：前面是介绍，这里是条款
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Text(
              '本应用不提供、不存储、不分发任何内容，使用后果由使用者自行承担。'
              '权利人如认为侵权，可通过 GitHub Issues 联系处理。',
              style: AppText.caption.copyWith(
                fontSize: 12,
                height: 1.78,
                color: AppColors.textSecondary.withValues(alpha: 0.6),
              ),
            ),
          ),

          Container(height: 1, color: AppColors.line.withValues(alpha: 0.7)),
          InkWell(
            onTap: () => openUrl(AppInfo.repoUrl),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 15),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.link_rounded,
                    size: 15,
                    color: AppColors.textSecondary.withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'github.com/${AppInfo.repo}',
                      style: AppText.caption.copyWith(
                        fontSize: 12.5,
                        letterSpacing: 0.2,
                        color: AppColors.accent.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 17,
                    color: AppColors.accent.withValues(alpha: 0.45),
                  ),
                ],
              ),
            ),
          ),
          Container(height: 1, color: AppColors.line.withValues(alpha: 0.7)),

          const SizedBox(height: 18),
          Center(
            child: Container(
              width: 26,
              height: 1,
              color: AppColors.line.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Text(
              '一律千篇　一曲万年',
              style: AppText.caption.copyWith(
                fontSize: 13,
                letterSpacing: 3.5,
                color: AppColors.accent.withValues(alpha: 0.85),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              'By：${AppInfo.author}',
              style: AppText.caption.copyWith(
                letterSpacing: 0.3,
                color: AppColors.textSecondary.withValues(alpha: 0.75),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Para extends StatelessWidget {
  final String text;

  const _Para(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Text(
        text,
        style: AppText.caption.copyWith(
          fontSize: 13.5,
          height: 1.85,
          color: AppColors.textPrimary.withValues(alpha: 0.82),
        ),
      ),
    );
  }
}
