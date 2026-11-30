import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../app_info.dart';
import '../theme.dart';
import '../utils/browser.dart';

/// 首次启动的「开始之前」。
///
/// 挡在主界面前面，点「知道了」才写入设置。只有「不同意」和「知道了」，
/// 没有关闭按钮——不同意就是退出，这个语义才立得住。
///
/// [readOnly] 为 true 时它只当「条款全文」用：由引导页的书名号打开，
/// 不碰设置，底部只留一个「关闭」。
class DisclaimerPage extends StatelessWidget {
  const DisclaimerPage({super.key, this.readOnly = false});

  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 作为全文页时，返回就是关掉它，没什么不能退的
      canPop: readOnly,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(28, 44, 28, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '开始之前',
                        style: AppText.pageTitle.copyWith(fontSize: 25),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        width: 26,
                        height: 1,
                        color: AppColors.line,
                      ),
                      const SizedBox(height: 26),
                      const _Para('这个应用本身不含任何音频。'),
                      const _Para(
                        '它只是从你自己的 B 站账号里，把视频的声音取下来，存到这台手机上。',
                      ),
                      const _Para(
                        '开发者没有服务器，也拿不到你的数据。登录用的 Cookie 只存在本机，'
                        '缓存、歌单也一样。删掉应用，它们就一起没了。',
                      ),
                      const _Para('取下来的内容，自己听就好。别拿去卖，也别再传给别人。'),
                      const SizedBox(height: 10),
                      Text(
                        '本应用为本地工具，不提供、不存储、不分发任何音视频内容。'
                        '所有内容均由使用者通过本人账号获取，并仅保存于其设备本地。'
                        '使用本应用产生的一切后果，由使用者自行承担。'
                        '若权利人认为本应用侵犯其合法权益，可通过项目仓库的 Issues 渠道联系，'
                        '我们将及时处理。',
                        style: AppText.caption.copyWith(
                          fontSize: 12,
                          height: 1.75,
                          color: AppColors.textSecondary.withValues(alpha: 0.62),
                        ),
                      ),
                      const SizedBox(height: 26),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => openUrl(AppInfo.issuesUrl),
                        child: Text(
                          '${AppInfo.repoUrl}/issues',
                          style: AppText.caption.copyWith(
                            fontSize: 12,
                            color: AppColors.accent.withValues(alpha: 0.8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
                child: readOnly
                    ? _Button(
                        label: '关闭',
                        primary: true,
                        onTap: () => Navigator.of(context).maybePop(),
                      )
                    : Row(
                        children: <Widget>[
                          Expanded(
                            child: _Button(
                              label: '不同意',
                              onTap: () => SystemNavigator.pop(),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _Button(
                              label: '知道了',
                              primary: true,
                              onTap: () =>
                                  AppScope.of(context).settings.acceptDisclaimer(),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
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
      padding: const EdgeInsets.only(bottom: 17),
      child: Text(
        text,
        style: AppText.caption.copyWith(
          fontSize: 14,
          height: 1.85,
          color: AppColors.textPrimary.withValues(alpha: 0.86),
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  final String label;
  final bool primary;
  final VoidCallback onTap;

  const _Button({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? AppColors.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          border: primary
              ? null
              : Border.all(color: AppColors.line, width: 1),
        ),
        child: Text(
          label,
          style: AppText.trackTitle.copyWith(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: primary ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
