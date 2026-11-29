import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import 'app_settings.dart';

/// 比较两个点分版本号。
///
/// 返回正数表示 [a] 更新。必须逐段当数字比：千律的版本号是十进制进位的
/// （1.3.9 之后是 1.4.0），但字符串比较会把 "1.3.10" 判成比 "1.3.9" 旧。
int compareVersions(String a, String b) {
  final x = a.split('.');
  final y = b.split('.');
  final n = x.length > y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final xi = i < x.length ? (int.tryParse(x[i]) ?? 0) : 0;
    final yi = i < y.length ? (int.tryParse(y[i]) ?? 0) : 0;
    if (xi != yi) return xi - yi;
  }
  return 0;
}

/// 去 GitHub 问最新版本。
///
/// 只做「提醒」，不下载也不安装——apk 只能由系统安装器装，能做的上限
/// 就是给个链接跳浏览器。
class UpdateChecker extends ChangeNotifier {
  UpdateChecker(this.settings);

  final AppSettings settings;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
    ),
  );

  bool checking = false;

  /// 最近一次检查失败了（多半是连不上 api.github.com）
  bool failed = false;

  /// 服务器上的最新版本号，例如 "1.3.9"
  String? latest;

  /// release 页面地址，拿不到就用固定的 releases/latest
  String releasesPage = AppInfo.releasesUrl;

  /// 直接指向 apk 附件的地址。有了它才能拼镜像前缀做应用内下载；
  /// 启动时的缓存命中不含这个，所以真正下载前会强制再查一次。
  String? apkUrl;

  String apkName = 'qianlv.apk';

  bool get hasUpdate =>
      latest != null && compareVersions(latest!, AppInfo.version) > 0;

  /// 启动时调用一次。
  ///
  /// 24 小时内只真查一次：图省流量，也避开 GitHub 未登录请求每小时 60 次
  /// 的限额。关掉「自动检查更新」就完全不联网。
  Future<void> checkIfDue() async {
    if (!settings.autoCheckUpdate) return;

    final cached = settings.latestVersion;
    if (cached != null && cached.isNotEmpty) {
      latest = cached;
      notifyListeners();
    }

    final at = settings.updateCheckedAt;
    final due = at == null || DateTime.now().difference(at).inHours >= 24;
    if (!due) return;

    await check(silent: true);
  }

  /// [silent] 为 true 时不播「检查中」的界面变化，用于启动时的后台检查。
  Future<void> check({bool silent = false}) async {
    if (checking) return;
    checking = true;
    failed = false;
    if (!silent) notifyListeners();

    try {
      final res = await _dio.get<dynamic>(
        'https://api.github.com/repos/${AppInfo.repo}/releases/latest',
        options: Options(
          headers: <String, dynamic>{'Accept': 'application/vnd.github+json'},
        ),
      );
      final data = res.data;
      final tag = data is Map ? (data['tag_name'] as String? ?? '') : '';
      final page = data is Map ? (data['html_url'] as String? ?? '') : '';
      final clean = tag.replaceFirst(RegExp('^v'), '');
      if (clean.isNotEmpty) {
        latest = clean;
        releasesPage = page.isEmpty ? AppInfo.releasesUrl : page;

        // 从附件里挑 apk：release 里可能还挂着源码包和校验文件
        apkUrl = null;
        final assets = data is Map ? (data['assets'] as List?) : null;
        for (final asset in assets ?? const <dynamic>[]) {
          if (asset is! Map) continue;
          final name = asset['name'] as String? ?? '';
          if (!name.endsWith('.apk')) continue;
          apkUrl = asset['browser_download_url'] as String?;
          apkName = name;
          break;
        }

        await settings.saveUpdateCheck(clean);
      } else {
        failed = true;
      }
    } catch (_) {
      // 国内直连 api.github.com 超时是常态，不该打扰用户。
      // 但时间要记下来，否则每次冷启动都白等 6 秒。
      failed = true;
      await settings.saveUpdateCheck(null);
    }

    checking = false;
    notifyListeners();
  }
}
