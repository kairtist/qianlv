import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../app_info.dart';
import '../utils/update_notification.dart';
import 'app_settings.dart';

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

/// 一次取流的结果。用于让外层决定「接着下」还是「换源」。
class _FetchResult {
  const _FetchResult({
    required this.done,
    required this.offset,
    required this.total,
    required this.etag,
    this.error = '',
  });

  final bool done;

  /// 落盘后的实际字节数，下次续传从这里开始
  final int offset;
  final int total;
  final String etag;
  final String error;
}

/// 应用内下载新版 apk。
///
/// 三条原则，都是踩过坑才定下来的：
///
/// 1. **支持断点续传**。四个源实测都回 206，而且 ETag 完全一致，所以
///    断了可以接着下，换源也能接着拼。
/// 2. **一次只用一个源**。开始后锁定，只有连续 10 秒一个字节都没来
///    才判定这条路死了，换下家接着下（不从头）。
/// 3. **进度交给原生前台服务**。用户关掉面板、切到别的应用，通知栏
///    那条进度还在，点一下能回到下载页。
class UpdateDownloader extends ChangeNotifier {
  UpdateDownloader(this.settings);

  final AppSettings settings;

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

  /// 用户主动取消
  bool _canceled = false;

  CancelToken? _currentToken;

  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime _lastPersist = DateTime.fromMillisecondsSinceEpoch(0);

  /// 点了取消。接口留着，通知栏那条「取消」按钮会调它。
  void cancel() {
    if (!downloading) return;
    _canceled = true;
    _currentToken?.cancel('canceled');
  }

  void reset() {
    // 正在下载时不能清状态——面板关掉不代表下载停了
    if (downloading) return;
    progress = 0;
    received = 0;
    total = 0;
    source = null;
    error = null;
    notifyListeners();
  }

  /// 下载到本地，返回文件路径；失败返回 null，原因在 [error] 里。
  ///
  /// [version] 用来判断残留的片段还能不能接着用：版本变了说明包换了，
  /// 宁可从零开始，也不要把两个版本的字节拼在一起。
  Future<String?> download({
    required String url,
    required String fileName,
    required String version,
  }) async {
    if (downloading) return null;

    downloading = true;
    _canceled = false;
    error = null;
    progress = 0;
    received = 0;
    total = 0;
    source = null;
    _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();

    Directory? dir;
    File? part;
    File? stateFile;
    var offset = 0;
    var etag = '';
    var expectTotal = 0;

    try {
      dir = await _updateDir();
      part = File('${dir.path}/$fileName.part');
      final target = File('${dir.path}/$fileName');
      stateFile = File('${dir.path}/state.json');

      // 上一次其实已经下好了（文件名带版本号，同名就是同一个包）。
      // 这时不该再花二十分钟重下一遍，直接交给安装器——用户在后台下完
      // 但划掉了通知的情况下，会走到这里。
      if (target.existsSync() && await _looksLikeApk(target)) {
        downloading = false;
        progress = 1;
        received = target.lengthSync();
        total = received;
        notifyListeners();
        await UpdateNotification.done(target.path);
        return target.path;
      }

      // 上次下到一半的残留：版本、文件名、地址三者都对得上才接着用
      final saved = await _readState(stateFile);
      if (saved != null &&
          saved['url'] == url &&
          saved['name'] == fileName &&
          saved['version'] == version &&
          part.existsSync()) {
        final len = part.lengthSync();
        final savedTotal = (saved['total'] as num?)?.toInt() ?? 0;
        if (len > 0 && savedTotal > len) {
          offset = len;
          etag = (saved['etag'] as String?) ?? '';
          expectTotal = savedTotal;
        }
      }

      if (offset == 0) {
        // 残留不可用，清干净重来
        etag = '';
        expectTotal = 0;
        if (part.existsSync()) await _quietDelete(part);
      }
      if (target.existsSync()) await _quietDelete(target);

      received = offset;
      total = expectTotal;
      progress = total > 0 ? received / total : 0;
      notifyListeners();

      await UpdateNotification.start(fileName: fileName, total: expectTotal);

      final order = await _order(url);
      var lastError = '';

      for (final prefix in order) {
        if (_canceled) break;
        source = prefix.isEmpty ? '直连' : Uri.parse(prefix).host;
        notifyListeners();

        // 同一个源最多试两次：一次正常的，断了再来一次续传。
        // 两次都不行才换源，避免一条线抖一下就跳到另一个域名。
        for (var attempt = 0; attempt < 2; attempt++) {
          if (_canceled) break;
          final before = offset;

          final r = await _fetchOnce(
            prefix: prefix,
            url: url,
            part: part,
            offset: offset,
            etag: etag,
            expectTotal: expectTotal,
            stateFile: stateFile,
            version: version,
            name: fileName,
          );

          offset = r.offset;
          if (r.etag.isNotEmpty) etag = r.etag;
          if (r.total > 0) expectTotal = r.total;
          lastError = r.error;

          if (r.done) {
            // 长度对不上说明服务器提前收工，接着续而不是当成功
            if (expectTotal > 0 && part.lengthSync() != expectTotal) {
              lastError = '文件没下完整';
              continue;
            }
            if (!await _looksLikeApk(part)) {
              lastError = '下下来的不是安装包';
              await _quietDelete(part);
              offset = 0;
              etag = '';
              break; // 换源
            }

            await _quietDelete(target);
            await part.rename(target.path);
            await _quietDelete(stateFile); // 下完了，没有残留可言

            await settings.setLastGoodMirror(prefix);
            downloading = false;
            progress = 1;
            received = expectTotal;
            total = expectTotal;
            notifyListeners();
            await UpdateNotification.done(target.path);
            return target.path;
          }

          // 两次尝试之间一个字节都没多，就别死磕这个源了
          if (r.offset == before && attempt == 1) break;
        }
      }

      if (_canceled) {
        error = '已取消下载';
      } else {
        error = '几个下载源都没下完整，过一会儿再试';
        if (lastError.isNotEmpty) error = '$error（$lastError）';
      }
      downloading = false;
      notifyListeners();
      await UpdateNotification.stop(message: error);
      return null;
    } catch (e) {
      error = '下载失败：$e';
      downloading = false;
      notifyListeners();
      await UpdateNotification.stop(message: error);
      return null;
    }
  }

  /// 扫一遍下载目录，把「已经装上的版本」留下的包删掉。
  ///
  /// 文件名带版本号（qianlv-v1.4.8.apk），所以不用额外的账本：版本号不高于
  /// 当前在跑的版本，就说明那个包已经装上了，留着纯粹白占 20MB。
  /// 反过来，下好了还没装就重启，文件版本比当前高，一个字节都不碰。
  ///
  /// 认不出版本号的文件（state.json）不动，续传还用得着它。
  Future<void> purgeInstalled() async {
    if (downloading) return;
    Directory dir;
    try {
      final root = await getApplicationSupportDirectory();
      dir = Directory('${root.path}/update');
      // 目录都还没建，说明一次都没下过，不用费劲
      if (!dir.existsSync()) return;
    } catch (_) {
      return;
    }
    final current = _parseVersion(AppInfo.version);
    if (current == null) return;

    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync();
    } catch (_) {
      return;
    }

    for (final entity in entries) {
      if (entity is! File) continue;
      final name = entity.path.split('/').last;
      final v = _versionInName(name);
      if (v == null) continue;
      final stamp = _parseVersion(v);
      if (stamp == null) continue;
      if (_compareVersions(stamp, current) <= 0) {
        await _quietDelete(entity);
      }
    }
  }

  /// 丢掉某个下好的包，下次从头再来。
  ///
  /// 用在「包下完了但系统死活装不上」的情况：不清掉的话，下次点更新会
  /// 因为文件已存在而被直接复用，用户永远卡在同一个坏包上。
  Future<void> discard(String path) async {
    await _quietDelete(File(path));
    try {
      await _quietDelete(File('$path.part'));
      final dir = File(path).parent;
      await _quietDelete(File('${dir.path}/state.json'));
    } catch (_) {}
  }

  /// 从文件名里抠出版本号，抠不到返回 null。
  static String? _versionInName(String name) {
    final m = RegExp(r'v?(\d+\.\d+\.\d+)').firstMatch(name);
    return m?.group(1);
  }

  static List<int>? _parseVersion(String v) {
    final m = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(v);
    if (m == null) return null;
    return <int>[
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    ];
  }

  static int _compareVersions(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }

  /// 下载文件放在 files/update 而不是 cache/update。
  ///
  /// 缓存目录系统随时能清，在慢速网络下下二十分钟的东西，
  /// 有可能下到一半被清理器顺手删掉。files 目录没人碰。
  Future<Directory> _updateDir() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/update');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  /// 决定先试哪个源。
  ///
  /// 上次成功过的排第一；没有记录就并发探一圈（只发 HEAD，不下载内容），
  /// 谁握手快用谁。探测只在这一刻发生一次，之后整个下载过程都锁死一个源。
  Future<List<String>> _order(String url) async {
    final last = settings.lastGoodMirror;
    if (last != null && kMirrorPrefixes.contains(last)) {
      return <String>[last, ...kMirrorPrefixes.where((p) => p != last)];
    }
    return _rank(url);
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
                  sendTimeout: const Duration(seconds: 3),
                  receiveTimeout: const Duration(seconds: 3),
                  validateStatus: (code) => code != null && code < 400,
                ),
              )
              .timeout(const Duration(seconds: 3));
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

  /// 从一个源取一次，能续就续。
  Future<_FetchResult> _fetchOnce({
    required String prefix,
    required String url,
    required File part,
    required int offset,
    required String etag,
    required int expectTotal,
    required File stateFile,
    required String version,
    required String name,
  }) async {
    final cancel = CancelToken();
    _currentToken = cancel;

    Timer? stall;
    IOSink? sink;
    var written = offset;
    var totalOut = expectTotal;
    var etagOut = etag;
    String? failure;

    void armStall() {
      stall?.cancel();
      // 10 秒一个字节都没来，基本可以判定这条线死了
      stall = Timer(const Duration(seconds: 10), () {
        if (!cancel.isCancelled) cancel.cancel('stalled');
      });
    }

    try {
      final headers = <String, dynamic>{};
      if (offset > 0) {
        headers['Range'] = 'bytes=$offset-';
        // ETag 一致才续；文件换了服务器会忽略 Range 直接回 200，
        // 下面检测到 200 就把文件清空重写，绝不拼接两个不同的包
        if (etag.isNotEmpty) headers['If-Range'] = etag;
      }

      armStall();
      final res = await _dio.get<ResponseBody>(
        prefix.isEmpty ? url : '$prefix$url',
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          headers: headers,
          receiveTimeout: const Duration(seconds: 20),
          validateStatus: (code) => code != null && code < 400,
        ),
        cancelToken: cancel,
      );

      final code = res.statusCode ?? 0;
      final newEtag = res.headers.value('etag');
      if (newEtag != null && newEtag.isNotEmpty) etagOut = newEtag;

      var start = offset;

      if (code == 206) {
        final cr = res.headers.value('content-range');
        final m = RegExp(r'bytes\s+(\d+)-(\d+)/(\d+|\*)').firstMatch(cr ?? '');
        if (m == null) {
          failure = '镜像没给断点信息';
        } else {
          start = int.parse(m.group(1)!);
          final tail = m.group(3)!;
          if (tail != '*') totalOut = int.parse(tail);
          // 服务器给的起点和本地文件长度对不上，续下去就是坏包
          if (start != offset) failure = '断点和本地文件对不上';
        }
      } else if (code == 200) {
        // 不支持续传，或者 ETag 变了。从头来，覆盖写
        start = 0;
        final cl = res.headers.value(Headers.contentLengthHeader);
        totalOut = int.tryParse(cl ?? '') ?? 0;
      } else {
        failure = 'HTTP $code';
      }

      if (failure == null) {
        written = start;
        received = written;
        if (totalOut > 0) total = totalOut;
        notifyListeners();

        sink = part.openWrite(
          mode: start > 0 ? FileMode.append : FileMode.write,
        );

        await for (final chunk in res.data!.stream) {
          sink.add(chunk);
          written += chunk.length;
          received = written;
          total = totalOut;
          if (totalOut > 0) progress = written / totalOut;
          armStall();

          final now = DateTime.now();
          if (now.difference(_lastNotify).inMilliseconds > 400) {
            _lastNotify = now;
            notifyListeners();
            unawaited(UpdateNotification.progress(written, totalOut));
            if (now.difference(_lastPersist).inMilliseconds > 1000) {
              _lastPersist = now;
              unawaited(
                _writeState(stateFile, <String, dynamic>{
                  'url': url,
                  'name': name,
                  'version': version,
                  'etag': etagOut,
                  'total': totalOut,
                  'received': written,
                }),
              );
            }
          }
        }
      }
    } on DioException catch (e) {
      failure = e.message ?? '连接中断';
    } catch (e) {
      failure = '$e';
    } finally {
      stall?.cancel();
      _currentToken = null;
      try {
        await sink?.flush();
      } catch (_) {}
      try {
        await sink?.close();
      } catch (_) {}
    }

    // 以磁盘上真实的长度为准：sink 是带缓冲的，写给内存不等于落盘
    var actual = written;
    try {
      if (part.existsSync()) actual = part.lengthSync();
    } catch (_) {}

    if (failure != null) {
      unawaited(
        _writeState(stateFile, <String, dynamic>{
          'url': url,
          'name': name,
          'version': version,
          'etag': etagOut,
          'total': totalOut,
          'received': actual,
        }),
      );
      return _FetchResult(
        done: false,
        offset: actual,
        total: totalOut,
        etag: etagOut,
        error: failure,
      );
    }

    // 服务器提前收工：还差一截，交给外层接着续
    if (totalOut > 0 && actual < totalOut) {
      return _FetchResult(
        done: false,
        offset: actual,
        total: totalOut,
        etag: etagOut,
        error: '连接提前断开',
      );
    }

    return _FetchResult(
      done: true,
      offset: actual,
      total: totalOut,
      etag: etagOut,
    );
  }

  /// apk 就是 zip，头两字节必须是 PK。代理返回错误页时，有些会带着
  /// 200 和一小段 HTML，靠这个能挡住。
  Future<bool> _looksLikeApk(File file) async {
    try {
      if (file.lengthSync() < 1024 * 512) return false;
      final head = await file.openRead(0, 2).first;
      return head.length >= 2 && head[0] == 0x50 && head[1] == 0x4B;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> _readState(File file) async {
    try {
      if (!file.existsSync()) return null;
      final raw = await file.readAsString();
      final data = jsonDecode(raw);
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeState(File file, Map<String, dynamic> data) async {
    try {
      await file.writeAsString(jsonEncode(data), flush: false);
    } catch (_) {}
  }

  Future<void> _quietDelete(File? file) async {
    try {
      if (file != null && file.existsSync()) await file.delete();
    } catch (_) {}
  }
}
