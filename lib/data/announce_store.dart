import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'app_settings.dart';

/// 一条远程公告。只放文字和链接，不执行任何东西。
class Announce {
  const Announce({
    required this.id,
    required this.title,
    required this.body,
    this.link = '',
    this.until,
  });

  final String id;
  final String title;
  final String body;
  final String link;
  final DateTime? until;

  /// 过期的判定：`until` 写日期（如 2027-01-15）时那天整天都还算数，
  /// 写了具体时间的就按那个时刻算。
  bool isExpired(DateTime now) => until != null && now.isAfter(until!);

  /// 解析失败返回 null（格式不对），id 为空按「没有公告」处理，
  /// 两种情况在 [AnnounceStore.refresh] 里分开对待。
  static Announce? tryParse(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      final id = '${data['id'] ?? ''}'.trim();
      if (id.isEmpty) return null;
      final title = '${data['title'] ?? ''}'.trim();
      final body = '${data['body'] ?? ''}'.trim();
      final link = '${data['link'] ?? ''}'.trim();
      DateTime? until;
      final rawUntil = '${data['until'] ?? ''}'.trim();
      if (rawUntil.isNotEmpty) {
        final parsed = DateTime.tryParse(rawUntil);
        if (parsed != null) {
          // 只写了日期就让它管到当天结束
          until = rawUntil.length <= 10
              ? parsed.add(const Duration(days: 1))
              : parsed;
        }
      }
      return Announce(
        id: id,
        title: title,
        body: body,
        link: link,
        until: until,
      );
    } catch (_) {
      return null;
    }
  }
}

/// 公告的拉取与缓存。
///
/// 拉的是仓库根目录的 `announce.json`：改一个文件就等于换了公告，
/// 不用发版。先走 jsDelivr（国内通常比 GitHub 快），不通再退回 raw。
/// 两边都拉不到就继续用上次缓存，绝不弹错、不拦启动。
class AnnounceStore extends ChangeNotifier {
  AnnounceStore(this.settings) {
    _current = _parseCached(settings.announceRaw);
  }

  final AppSettings settings;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );

  static const List<String> sources = <String>[
    'https://cdn.jsdelivr.net/gh/kairtist/qianlv@master/announce.json',
    'https://raw.githubusercontent.com/kairtist/qianlv/master/announce.json',
  ];

  Announce? _current;

  /// 现在该不该显示公告。已关过、已过期的都不给。
  Announce? get current {
    final a = _current;
    if (a == null) return null;
    if (a.isExpired(DateTime.now())) return null;
    if (settings.announceDismissed.contains(a.id)) return null;
    return a;
  }

  Announce? _parseCached(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return Announce.tryParse(raw);
  }

  Future<void> refresh() async {
    for (final url in sources) {
      try {
        final res = await _dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        );
        final raw = res.data;
        if (res.statusCode != 200 || raw == null) continue;

        Object? data;
        try {
          data = jsonDecode(raw);
        } catch (_) {
          continue; // 源坏了，换下一个
        }
        if (data is! Map) continue;

        final id = '${data['id'] ?? ''}'.trim();
        if (id.isEmpty) {
          // 合法的「没有公告」：把旧缓存一起清掉
          await settings.saveAnnounceRaw(raw);
          _current = null;
          notifyListeners();
          return;
        }

        final parsed = Announce.tryParse(raw);
        if (parsed == null) continue;
        await settings.saveAnnounceRaw(raw);
        _current = parsed;
        notifyListeners();
        return;
      } catch (_) {
        // 下一个源
      }
    }
  }

  Future<void> dismiss() async {
    final a = _current;
    if (a == null) return;
    await settings.dismissAnnounce(a.id);
    notifyListeners();
  }
}
