import 'dart:convert';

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

/// 一条版本说明。发版时 Release 正文写的那一句话。
class ReleaseNote {
  const ReleaseNote({required this.version, required this.body});

  final String version;
  final String body;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'body': body,
      };

  static ReleaseNote? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final v = raw['version'];
    if (v is! String || v.isEmpty) return null;
    final b = raw['body'];
    return ReleaseNote(version: v, body: b is String ? b : '');
  }
}

/// 更新检查用的镜像前缀，`''` 表示直连。
///
/// 2026-11 实测：只有 `gh-proxy.com` 肯转发 api.github.com，
/// 返回的 tag 列表和直连逐条一致。而 `ghfast.top` / `ghproxy.net` 对 api
/// 一律 403（它们只放行 release 和 raw），所以**不能**复用
/// `update_downloader.dart` 里那串附件镜像——那三个里有两个对 api 是死的，
/// 套上去只会白等两轮超时。
const List<String> kApiPrefixes = <String>[
  '',
  'https://gh-proxy.com/',
];

/// 去 GitHub 问最新版本。
///
/// 现在拉的是 release 列表而不是单个 latest：跨好几个版本更新时，
/// 用户需要知道中间每一版改了什么，只说「更新到 1.4.6」等于什么也没说。
class UpdateChecker extends ChangeNotifier {
  UpdateChecker(this.settings) {
    _restoreNotes();
  }

  final AppSettings settings;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );

  bool checking = false;

  /// 最近一次检查失败了（多半是连不上 api.github.com）
  bool failed = false;

  /// 服务器上的最新版本号，例如 "1.4.5"
  String? latest;

  /// release 页面地址，拿不到就用固定的 releases/latest
  String releasesPage = AppInfo.releasesUrl;

  /// 直接指向 apk 附件的地址。有了它才能拼镜像前缀做应用内下载；
  /// 启动时的缓存命中不含这个，所以真正下载前会强制再查一次。
  String? apkUrl;

  String apkName = 'qianlv.apk';

  /// 比当前版本新的所有版本说明，新的在前。
  ///
  /// 从 1.4.0 直接升到 1.4.6 时，这里会是 1.4.6 / 1.4.5 / 1.4.4 / 1.4.3 / 1.4.2 / 1.4.1
  /// 六条——用户能看到自己错过了什么，而不是只看到最后一句。
  List<ReleaseNote> notes = const <ReleaseNote>[];

  bool get hasUpdate =>
      latest != null && compareVersions(latest!, AppInfo.version) > 0;

  /// 该不该弹窗问用户。
  ///
  /// 被「忽略此版本」压住的版本不再提示；等服务器上的版本号超过它，
  /// 自然会重新问一次。
  bool get shouldPrompt =>
      hasUpdate && settings.ignoredVersion != latest;

  void _restoreNotes() {
    final raw = settings.updateNotes;
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw);
      if (list is! List) return;
      notes = list
          .map(ReleaseNote.fromJson)
          .whereType<ReleaseNote>()
          .toList(growable: false);
    } catch (_) {
      // 存档坏了就当没有，下次联网会重写
    }
  }

  /// 启动时调用。每次都真查一次。
  ///
  /// GitHub 未登录限额是 60 次/小时，一次冷启动一次，远远够用。
  Future<void> checkOnLaunch() async {
    if (!settings.autoCheckUpdate) return;
    await check(silent: true);
  }

  /// 上一次成功的源前缀。同一次运行里先试它，省掉一轮必然的超时。
  static String _lastGood = '';

  /// 按顺序试各个源，谁先给出一份列表就用谁。
  ///
  /// 直连不通是最常见的情况（国内网络下 api.github.com 时好时坏），
  /// 这时退回镜像。全部不通才返回 null，外层照旧记一次失败。
  Future<dynamic> _fetchReleases() async {
    for (final String prefix in _candidates()) {
      try {
        final res = await _dio.get<dynamic>(
          '${prefix}https://api.github.com/repos/${AppInfo.repo}'
          '/releases?per_page=40',
          options: Options(
            headers: <String, dynamic>{'Accept': 'application/vnd.github+json'},
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
        if (res.data is List) {
          _lastGood = prefix;
          return res.data;
        }
      } catch (_) {
        // 这一条不通，换下一条。失败是常态，不往外抛
      }
    }
    return null;
  }

  List<String> _candidates() {
    final List<String> list = <String>[...kApiPrefixes];
    if (_lastGood.isNotEmpty) {
      list.remove(_lastGood);
      list.insert(0, _lastGood);
    }
    return list;
  }

  /// [silent] 为 true 时不播「检查中」的界面变化，用于启动时的后台检查。
  Future<void> check({bool silent = false}) async {
    if (checking) return;
    checking = true;
    failed = false;
    if (!silent) notifyListeners();

    try {
      // 多拉一些，跨版本更新时能把中间每一条都列出来
      final data = await _fetchReleases();

      if (data is! List) {
        failed = true;
        // 所有源都没拿到，把记录清掉，免得界面上还挂着上次的成功时间
        await settings.saveUpdateCheck(null);
      } else {
        final parsed = <ReleaseNote>[];
        String? newest;
        String page = '';
        String? url;
        var name = 'qianlv.apk';
        Map? newestRaw;

        for (final item in data) {
          if (item is! Map) continue;
          if (item['draft'] == true) continue;
          final tag = (item['tag_name'] as String? ?? '')
              .replaceFirst(RegExp('^v'), '');
          if (tag.isEmpty) continue;

          if (newest == null || compareVersions(tag, newest) > 0) {
            newest = tag;
            newestRaw = item;
          }

          // 只留比当前这条应用新的版本。等于当前的没必要列，
          // 更旧的更没必要——用户已经装过了。
          if (compareVersions(tag, AppInfo.version) > 0) {
            parsed.add(ReleaseNote(
              version: tag,
              body: (item['body'] as String? ?? '').trim(),
            ));
          }
        }

        if (newest != null) {
          latest = newest;
          notes = parsed
            ..sort((a, b) => compareVersions(b.version, a.version));

          if (newestRaw != null) {
            page = newestRaw['html_url'] as String? ?? '';
            final assets = newestRaw['assets'] as List?;
            for (final asset in assets ?? const <dynamic>[]) {
              if (asset is! Map) continue;
              final fileName = asset['name'] as String? ?? '';
              if (!fileName.endsWith('.apk')) continue;
              url = asset['browser_download_url'] as String?;
              name = fileName;
              break;
            }
          }
          releasesPage = page.isEmpty ? AppInfo.releasesUrl : page;
          apkUrl = url;
          apkName = name;

          await settings.saveUpdateCheck(newest);
          await settings.saveUpdateNotes(
            jsonEncode(notes.map((n) => n.toJson()).toList()),
          );
        } else {
          failed = true;
        }
      }
    } catch (_) {
      // 国内直连 api.github.com 超时是常态，不该打扰用户。
      // 但时间要记下来，否则每次冷启动都白等。
      failed = true;
      await settings.saveUpdateCheck(null);
    }

    checking = false;
    notifyListeners();
  }
}
