import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// 国内直连 GitHub 的 release 附件经常几十 KB/s，甚至中途断流。
///
/// 空串表示直连，其余是公益镜像，把原链接整段拼在前缀后面即可。
/// 这几个是 2026 年 11 月实测还能用的，公益站会失效，所以不写死一个。
const List<String> kMirrorPrefixes = <String>[
  '',
  'https://ghfast.top/',
  'https://gh-proxy.com/',
  'https://ghproxy.net/',
];

/// 应用内下载新版 apk。
///
/// 做法：先并发探一圈，谁握手快就先用谁；下到一半卡住超过 12 秒就换下家。
/// 全程带进度，界面不用自己去算。
class UpdateDownloader extends ChangeNotifier {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );

  bool downloading = false;

  /// 0~1，服务器没给 content-length 时就一直是 0
  double progress = 0;

  int received = 0;
  int total = 0;

  /// 当前用的源，显示成「直连」或域名
  String? source;

  String? error;

  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  void reset() {
    downloading = false;
    progress = 0;
    received = 0;
    total = 0;
    source = null;
    error = null;
    notifyListeners();
  }

  /// 下载到缓存目录，返回文件路径；失败返回 null，原因在 [error] 里。
  Future<String?> download({
    required String url,
    required String fileName,
  }) async {
    if (downloading) return null;
    downloading = true;
    error = null;
    progress = 0;
    received = 0;
    total = 0;
    notifyListeners();

    try {
      final root = await getTemporaryDirectory();
      final dir = Directory('${root.path}/update');
      if (dir.existsSync()) {
        // 先把上一次的残留清掉，不然缓存目录会攒下好几个 20MB
        for (final entity in dir.listSync()) {
          try {
            entity.deleteSync();
          } catch (_) {
            // 删不掉就算了，反正马上会被覆盖
          }
        }
      } else {
        await dir.create(recursive: true);
      }
      final target = File('${dir.path}/$fileName');

      final order = await _rank(url);
      for (final prefix in order) {
        source = prefix.isEmpty ? '直连' : Uri.parse(prefix).host;
        progress = 0;
        received = 0;
        total = 0;
        notifyListeners();

        if (await _fetch(prefix, url, target)) {
          downloading = false;
          progress = 1;
          notifyListeners();
          return target.path;
        }
      }

      error = '几个下载源都失败了，过一会儿再试';
      downloading = false;
      notifyListeners();
      return null;
    } catch (e) {
      error = '下载失败：$e';
      downloading = false;
      notifyListeners();
      return null;
    }
  }

  /// 并发 HEAD 打分，快的排前面。都探不通就按原顺序硬试。
  Future<List<String>> _rank(String url) async {
    final scores = await Future.wait(
      kMirrorPrefixes.map((prefix) async {
        final watch = Stopwatch()..start();
        try {
          await _dio
              .head<void>(
                prefix.isEmpty ? url : '$prefix$url',
                options: Options(
                  sendTimeout: const Duration(seconds: 4),
                  receiveTimeout: const Duration(seconds: 4),
                  validateStatus: (code) => code != null && code < 400,
                ),
              )
              .timeout(const Duration(seconds: 4));
          return MapEntry<String, int>(prefix, watch.elapsedMilliseconds);
        } catch (_) {
          return MapEntry<String, int>(prefix, 1 << 20);
        }
      }),
    );

    final reachable = scores.where((e) => e.value < (1 << 20)).toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    if (reachable.isEmpty) return kMirrorPrefixes;
    return reachable.map((e) => e.key).toList();
  }

  Future<bool> _fetch(String prefix, String url, File target) async {
    final cancel = CancelToken();
    Timer? stall;
    final sink = target.openWrite();
    var ok = false;

    void armStall() {
      stall?.cancel();
      // 12 秒一点数据都没来，基本可以判定这条线死了
      stall = Timer(const Duration(seconds: 12), () => cancel.cancel('stalled'));
    }

    try {
      final res = await _dio.get<ResponseBody>(
        prefix.isEmpty ? url : '$prefix$url',
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          receiveTimeout: const Duration(seconds: 20),
        ),
        cancelToken: cancel,
      );

      final length = res.headers.value(Headers.contentLengthHeader);
      total = int.tryParse(length ?? '') ?? 0;
      armStall();

      await for (final chunk in res.data!.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) progress = received / total;
        armStall();

        // 每个 chunk 都通知会把主线程刷爆，按 80ms 节流
        final now = DateTime.now();
        if (now.difference(_lastNotify).inMilliseconds > 80) {
          _lastNotify = now;
          notifyListeners();
        }
      }

      await sink.flush();
      ok = true;
    } catch (_) {
      ok = false;
    } finally {
      stall?.cancel();
      await sink.close();
    }

    if (!ok) {
      if (target.existsSync()) {
        try {
          await target.delete();
        } catch (_) {}
      }
      return false;
    }

    // 校验：apk 就是 zip，头两字节必须是 PK。代理返回错误页时，
    // 有些会带着 200 和一小段 HTML，靠这个能挡住。
    if (target.lengthSync() < 1024 * 512) return false;
    final head = await target.openRead(0, 2).first;
    if (head.length < 2 || head[0] != 0x50 || head[1] != 0x4B) {
      try {
        await target.delete();
      } catch (_) {}
      return false;
    }
    return true;
  }
}
