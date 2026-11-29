import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// 关于软件。从「设置 → 关于」进入。
///
/// 排版刻意学那些老实的小工具：不写小标题，一段一件事，读完就到底。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const String appName = '千律';
  static const String appVersion = '1.3.7';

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
              appName,
              style: AppText.pageTitle.copyWith(fontSize: 22),
            ),
          ),
          const SizedBox(height: 5),
          Center(
            child: Text(
              appVersion,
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
          const _Para('只供个人收听，不做内容分发。歌的版权归原 UP 主，别传播，也别拿去卖。'),

          const SizedBox(height: 20),
          Center(
            child: Container(
              width: 26,
              height: 1,
              color: AppColors.line.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              'By：凯尔希の透明饭盒',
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
