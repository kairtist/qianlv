import 'package:dio/dio.dart';

import '../models/bili_extras.dart';
import '../models/track.dart';
import 'wbi.dart';

class BiliException implements Exception {
  final String message;
  BiliException(this.message);

  @override
  String toString() => message;
}

/// 视频的一个分 P
class VideoPart {
  final String title;
  final int cid;
  final int duration;

  /// B 站原始分 P 序号（从 1 开始）
  final int index;

  /// 这一 P 自己的简介。多数投稿是空的，空的时候用整个视频的简介兜底。
  final String desc;

  const VideoPart({
    required this.title,
    required this.cid,
    required this.duration,
    this.index = 1,
    this.desc = '',
  });
}

/// 一个视频的完整信息
class VideoDetail {
  final String bvid;
  final int aid;
  final String title;
  final String author;
  final String cover;

  /// 整个视频的简介原文
  final String desc;

  final List<VideoPart> parts;

  /// 链接里带的 ?p=3 指定的那一 P。没有就是 null。
  final int? preferredIndex;

  const VideoDetail({
    required this.bvid,
    this.aid = 0,
    required this.title,
    required this.author,
    required this.cover,
    required this.parts,
    this.desc = '',
    this.preferredIndex,
  });

  /// 链接点了第 P 之后，默认勾选的那一条
  int? get preferredCid {
    final want = preferredIndex;
    if (want == null) return null;
    for (final part in parts) {
      if (part.index == want) return part.cid;
    }
    return null;
  }

  /// 转成可入库的曲目。多 P 视频会拆成多首，每首都是独立的一条，
  /// 只是额外记着它来自哪个视频、是第几 P。
  List<Track> toTracks() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final multi = parts.length > 1;
    return parts.map((p) {
      return Track(
        bvid: bvid,
        cid: p.cid,
        title: title,
        partTitle: multi ? p.title : '',
        partIndex: multi ? p.index : 0,
        author: author,
        cover: cover,
        duration: p.duration,
        addedAt: now,
        // 分 P 自己写了简介就用它，没写就用整个视频的
        desc: p.desc.trim().isNotEmpty ? p.desc : desc,
      );
    }).toList();
  }
}

/// 一条可下载的音轨
class AudioStream {
  const AudioStream({
    required this.id,
    required this.bandwidth,
    required this.url,
    this.mimeType = '',
  });

  /// B 站音轨 id：30280 / 30232 / 30216
  final int id;

  /// 实际编码带宽（bps）
  final int bandwidth;

  final String url;

  /// dash 里的 mimeType，形如 audio/mp4 或 audio/flac
  final String mimeType;

  /// 按秒数估算下载下来多大，列表里用来显示「约 x MB」
  int estimateBytes(int seconds) =>
      seconds <= 0 || bandwidth <= 0 ? 0 : (bandwidth * seconds / 8).round();

  /// 无损音轨（30251）是 FLAC，其余是 AAC。存盘的扩展名跟着这个走，
  /// 不然播放器会拿 AAC 的解码器去解 FLAC。
  bool get isFlac =>
      id == 30251 || mimeType.contains('flac') || url.contains('.flac');

  String get extension => isFlac ? 'flac' : 'm4a';
}

class _AudioStreamCache {
  _AudioStreamCache(this.streams, this.at);

  final List<AudioStream> streams;
  final DateTime at;
}

class BiliApi {
  static const String ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const String referer = 'https://www.bilibili.com/';

  /// 音轨优先级：192k AAC > 132k > 64k。数字是 B 站内部的 audio id。
  static const List<int> _preferredAudioIds = <int>[30280, 30232, 30216];

  final Dio _dio;

  WbiKeys? _wbiKeys;
  DateTime? _wbiFetchedAt;

  /// 登录后拿到的 Cookie 串，为空表示未登录
  String? cookie;

  /// 游客 Cookie（buvid3 等）。B 站现在对没有 buvid3 的请求
  /// 会直接返回风控页，第一次搜索/取视频信息就会莫名其妙失败。
  String? _guestCookie;
  bool _guestTried = false;

  BiliApi()
    : _dio = Dio(
        BaseOptions(
          baseUrl: 'https://api.bilibili.com',
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 20),
          // 统一带上 Referer 和 UA，否则大量接口直接 403
          headers: <String, dynamic>{
            'User-Agent': ua,
            'Referer': referer,
            'Origin': 'https://www.bilibili.com',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      ) {
    // 登录态统一在这里注入，业务代码不用每次手动带 Cookie
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final value = cookie;
          if (value != null && value.isNotEmpty) {
            options.headers['Cookie'] = value;
          } else if ((_guestCookie ?? '').isNotEmpty) {
            options.headers['Cookie'] = _guestCookie;
          }
          handler.next(options);
        },
      ),
    );
  }

  /// 第一次联网前先访问一次首页，把 buvid3 / b_nut 这类游客标识拿到。
  /// 没有它，`view` 会返回 HTML 风控页，表现出来就是「第一次搜索失败，
  /// 刷新一下又好了」。
  Future<void> _ensureGuestCookie() async {
    if (_guestTried || (cookie ?? '').isNotEmpty) return;
    _guestTried = true;
    try {
      final response = await _dio.get<dynamic>(
        'https://www.bilibili.com/',
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 500,
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      final raw = response.headers.map['set-cookie'] ?? const <String>[];
      final pairs = <String>[];
      for (final line in raw) {
        final head = line.split(';').first.trim();
        if (head.startsWith('buvid3=') ||
            head.startsWith('buvid4=') ||
            head.startsWith('b_nut=') ||
            head.startsWith('_uuid=')) {
          pairs.add(head);
        }
      }
      if (pairs.isNotEmpty) _guestCookie = pairs.join('; ');
    } catch (_) {
      // 拿不到就算了，不能因为它把整个流程卡死
    }
  }

  /// 从任意输入里解析出视频详情。
  /// 支持：BV 号、完整链接、b23.tv 短链、带各种追踪参数的分享文案。
  Future<VideoDetail> resolve(String input) async {
    await _ensureGuestCookie();
    final text = input.trim();
    if (text.isEmpty) {
      throw BiliException('先粘贴一个视频链接或 BV 号');
    }

    var bvid = extractBvid(text);
    if (bvid == null && text.contains('http')) {
      bvid = await _resolveShortLink(text);
    }
    if (bvid == null) {
      throw BiliException('没识别出 BV 号，换一条链接试试');
    }

    final response = await _dio.get<dynamic>(
      '/x/web-interface/view',
      queryParameters: <String, dynamic>{'bvid': bvid},
    );

    final data = response.data;
    if (data is! Map) throw BiliException('接口返回格式异常，可能被风控了，稍后再试');
    final code = data['code'];
    if (code != 0) {
      throw BiliException(
        data['message']?.toString() ?? '获取视频信息失败（code $code）',
      );
    }

    final detail = data['data'] as Map?;
    if (detail == null) throw BiliException('视频不存在或已被删除');

    final pages = (detail['pages'] as List?) ?? const <dynamic>[];
    final totalDesc = detail['desc']?.toString() ?? '';
    final parts = <VideoPart>[];
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      if (page is! Map) continue;
      parts.add(
        VideoPart(
          title: _cleanTitle(page['part']?.toString() ?? ''),
          cid: (page['cid'] as num?)?.toInt() ?? 0,
          duration: (page['duration'] as num?)?.toInt() ?? 0,
          index: (page['page'] as num?)?.toInt() ?? (i + 1),
          desc: page['desc']?.toString() ?? '',
        ),
      );
    }

    if (parts.isEmpty) {
      parts.add(
        VideoPart(
          title: _cleanTitle(detail['title']?.toString() ?? '未命名'),
          cid: (detail['cid'] as num?)?.toInt() ?? 0,
          duration: (detail['duration'] as num?)?.toInt() ?? 0,
          index: 1,
          desc: totalDesc,
        ),
      );
    }

    final owner = detail['owner'];
    return VideoDetail(
      bvid: bvid,
      aid: (detail['aid'] as num?)?.toInt() ?? 0,
      title: _cleanTitle(detail['title']?.toString() ?? '未命名'),
      author: (owner is Map ? owner['name']?.toString() : null) ?? '未知 UP 主',
      cover: _normalizeCover(detail['pic']?.toString() ?? ''),
      desc: totalDesc,
      parts: parts.where((p) => p.cid != 0).toList(),
      preferredIndex: _pageParam(text),
    );
  }

  /// 从链接里抠出 ?p=3 这种分 P 参数
  static int? _pageParam(String text) {
    final m = RegExp(r'[?&]p=(\d+)').firstMatch(text);
    final v = m == null ? null : int.tryParse(m.group(1)!);
    return (v == null || v <= 0) ? null : v;
  }

  /// 一次 playurl 就能拿到这个视频的全部音轨，缓存 25 分钟复用。
  /// 地址里的 auth_key 大约 2 小时过期，25 分钟留足余量。
  final Map<String, _AudioStreamCache> _streamCache =
      <String, _AudioStreamCache>{};

  /// 这个视频的全部音轨，按码率从高到低。
  ///
  /// 只有下载和「手动切音质」会调用，播放层永远只读本地文件。
  Future<List<AudioStream>> audioStreams(
    String bvid,
    int cid, {
    bool refresh = false,
  }) async {
    final key = '$bvid-$cid';
    final cached = _streamCache[key];
    if (!refresh &&
        cached != null &&
        DateTime.now().difference(cached.at).inMinutes < 25) {
      return cached.streams;
    }

    await _ensureGuestCookie();
    final keys = await _keys();
    final signed = wbiSign(<String, dynamic>{
      'bvid': bvid,
      'cid': cid,
      // 1296 = 16(DASH) | 256(杜比) | 1024(Hi-Res)。
      // 只传 16 的话服务器不会把 30251 无损流放进 dash.audio。
      'fnval': 1296,
      'fnver': 0,
      'fourk': 1,
    }, keys.mixinKey);

    final response = await _dio.get<dynamic>(
      '/x/player/wbi/playurl',
      queryParameters: signed,
      options: Options(
        headers: <String, dynamic>{
          'Referer': 'https://www.bilibili.com/video/$bvid',
        },
      ),
    );

    final data = response.data;
    if (data is! Map) throw BiliException('播放地址接口返回异常');
    final code = data['code'];
    if (code != 0) {
      throw BiliException(data['message']?.toString() ?? '解析音轨失败（code $code）');
    }

    final body = data['data'] as Map?;
    final dash = body?['dash'] as Map?;
    final audios = (dash?['audio'] as List?) ?? const <dynamic>[];
    if (audios.isEmpty) {
      throw BiliException('这个视频没有独立音轨，可能不是常规投稿');
    }

    final streams = <AudioStream>[];
    for (final audio in audios) {
      if (audio is! Map) continue;
      // 新旧接口字段命名不同，两种都兼容
      final url = (audio['baseUrl'] ?? audio['base_url'] ?? '').toString();
      if (url.isEmpty) continue;
      streams.add(
        AudioStream(
          id: (audio['id'] as num?)?.toInt() ?? 0,
          bandwidth: (audio['bandwidth'] as num?)?.toInt() ?? 0,
          url: url.replaceFirst('http://', 'https://'),
          mimeType: (audio['mimeType'] ?? audio['mime_type'] ?? '').toString(),
        ),
      );
    }
    if (streams.isEmpty) throw BiliException('音轨地址为空');

    // 高的在前，界面上不用再排
    streams.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    if (_streamCache.length > 24) _streamCache.clear();
    _streamCache[key] = _AudioStreamCache(streams, DateTime.now());
    return streams;
  }

  /// 按偏好挑一条音轨。
  ///
  /// [audioId] 是用户在音质列表里点的档位；为 0 或服务器没这条（比如老稿
  /// 只有 132k）就按 192k > 132k > 64k 的顺序退，最后兜底第一条。
  Future<AudioStream> audioStreamFor(
    String bvid,
    int cid, {
    int audioId = 0,
    bool refresh = false,
  }) async {
    final all = await audioStreams(bvid, cid, refresh: refresh);
    if (audioId != 0) {
      for (final stream in all) {
        if (stream.id == audioId) return stream;
      }
    }
    for (final wanted in _preferredAudioIds) {
      for (final stream in all) {
        if (stream.id == wanted) return stream;
      }
    }
    return all.first;
  }

  Future<WbiKeys> _keys() async {
    final cached = _wbiKeys;
    final fetchedAt = _wbiFetchedAt;
    if (cached != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt).inMinutes < 60) {
      return cached;
    }

    final response = await _dio.get<dynamic>('/x/web-interface/nav');
    final data = response.data;
    Map? wbiImg;
    if (data is Map) {
      final body = data['data'];
      if (body is Map) {
        wbiImg = body['wbi_img'] as Map?;
      }
    }
    if (wbiImg == null) {
      throw BiliException('拿不到 WBI 签名密钥，可能被风控了，稍后再试');
    }

    final imgUrl = wbiImg['img_url']?.toString() ?? '';
    final subUrl = wbiImg['sub_url']?.toString() ?? '';
    if (imgUrl.isEmpty || subUrl.isEmpty) {
      throw BiliException('签名密钥内容为空');
    }

    final keys = WbiKeys(
      WbiKeys.keyFromUrl(imgUrl),
      WbiKeys.keyFromUrl(subUrl),
    );
    _wbiKeys = keys;
    _wbiFetchedAt = DateTime.now();
    return keys;
  }

  Future<String?> _resolveShortLink(String url) async {
    final match = RegExp(r'https?://[^\s]+').firstMatch(url);
    if (match == null) return null;
    var target = match.group(0)!;
    target = target.replaceAll(RegExp(r'[，。！？,)\]】]+$'), '');
    try {
      final response = await _dio.get<dynamic>(
        target,
        options: Options(
          followRedirects: true,
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 400,
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      final real = response.realUri.toString();
      final found = extractBvid(real);
      if (found != null) return found;
      final body = response.data;
      if (body is String) return extractBvid(body);
    } on DioException catch (e) {
      final real = e.response?.realUri.toString() ?? '';
      final found = extractBvid(real);
      if (found != null) return found;
    }
    return null;
  }

  static String? extractBvid(String text) {
    final match = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(text);
    return match?.group(0);
  }

  static String _cleanTitle(String raw) => raw
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _normalizeCover(String url) {
    if (url.isEmpty) return '';
    var fixed = url.trim();
    // 搜索结果里的 pic 是协议相对地址（//i0.hdslb.com/...），
    // 不补协议的话图片组件根本发不出请求，封面就一直是占位图。
    if (fixed.startsWith('//')) {
      fixed = 'https:$fixed';
    } else if (fixed.startsWith('http://')) {
      fixed = 'https://${fixed.substring(7)}';
    }
    // 去掉 CDN 尺寸后缀，拿原图更清晰
    fixed = fixed.replaceAll(RegExp(r'@[^/]*$'), '');
    return fixed;
  }

  // ---------- 搜索 ----------

  /// 关键词搜索视频。返回空列表表示没有结果，不抛异常。
  Future<List<SearchItem>> search(String keyword, {int page = 1}) async {
    final text = keyword.trim();
    if (text.isEmpty) return <SearchItem>[];
    await _ensureGuestCookie();

    // 首次联网时 B 站偶发返回 -412 / -352，隔一会儿再试一次通常就通了。
    // 这样用户点第一次搜索就能出结果，不用手动再点一次。
    Map? data;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _dio.get<dynamic>(
          '/x/web-interface/search/type',
          queryParameters: <String, dynamic>{
            'search_type': 'video',
            'keyword': text,
            'page': page,
          },
        );
        final body = response.data;
        if (body is Map && body['code'] == 0) {
          data = body;
          break;
        }
        if (body is Map) data = body;
      } catch (_) {
        // 网络抖动也走重试
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 320));
        _guestTried = false;
        await _ensureGuestCookie();
      }
    }

    if (data == null) throw BiliException('搜索失败，检查一下网络再试');
    if (data['code'] != 0) {
      throw BiliException('搜索失败（${data['message'] ?? data['code']}）');
    }
    final result = (data['data'] as Map?)?['result'];
    if (result is! List) return <SearchItem>[];

    return result
        .whereType<Map>()
        .map(
          (item) => SearchItem(
            bvid: item['bvid']?.toString() ?? '',
            title: _cleanTitle(item['title']?.toString() ?? ''),
            author: item['author']?.toString() ?? '',
            cover: _normalizeCover(item['pic']?.toString() ?? ''),
            duration: _parseDuration(item['duration']?.toString() ?? ''),
            play: (item['play'] as num?)?.toInt() ?? 0,
          ),
        )
        .where((e) => e.bvid.isNotEmpty && e.title.isNotEmpty)
        .toList();
  }

  // ---------- 评论 ----------

  /// bvid 转 aid，评论接口只认 aid
  Future<int> aidOf(String bvid) async {
    await _ensureGuestCookie();
    final response = await _dio.get<dynamic>(
      '/x/web-interface/view',
      queryParameters: <String, dynamic>{'bvid': bvid},
    );
    final data = response.data;
    if (data is! Map) return 0;
    return ((data['data'] as Map?)?['aid'] as num?)?.toInt() ?? 0;
  }

  /// 只读评论：按热度排序，一次一页。
  /// 没登录时 B 站只回 3 条「热门预览」，登录后才会给完整分页，
  /// 所以返回的 total 远大于当前页时要提示用户登录。
  Future<(List<BiliComment>, int)> comments(
    int aid, {
    int page = 1,
    int pageSize = 20,
  }) async {
    await _ensureGuestCookie();
    final response = await _dio.get<dynamic>(
      '/x/v2/reply',
      queryParameters: <String, dynamic>{
        'type': 1,
        'oid': aid,
        'sort': 2, // 2 = 按热度
        'ps': pageSize,
        'pn': page,
      },
      options: Options(
        headers: <String, dynamic>{'Referer': 'https://www.bilibili.com/'},
      ),
    );
    final data = response.data;
    if (data is! Map) throw BiliException('评论接口返回异常，可能被风控了');
    if (data['code'] != 0) {
      throw BiliException('评论加载失败（${data['message'] ?? data['code']}）');
    }
    final payload = data['data'] as Map?;
    if (payload == null) return (<BiliComment>[], 0);

    final total = ((payload['page'] as Map?)?['count'] as num?)?.toInt() ?? 0;
    final replies = payload['replies'];
    if (replies is! List) return (<BiliComment>[], total);

    final items = replies
        .whereType<Map>()
        .map((r) {
          final member = r['member'] as Map? ?? const <String, dynamic>{};
          final content = r['content'] as Map? ?? const <String, dynamic>{};
          return BiliComment(
            user: member['uname']?.toString() ?? '匿名用户',
            avatar: _normalizeCover(member['avatar']?.toString() ?? ''),
            message: (content['message']?.toString() ?? '').trim(),
            like: (r['like'] as num?)?.toInt() ?? 0,
            ctime: (r['ctime'] as num?)?.toInt() ?? 0,
          );
        })
        .where((c) => c.message.isNotEmpty)
        .toList();

    return (items, total);
  }

  // ---------- 扫码登录 ----------

  Future<QrCodeInfo> qrGenerate() async {
    final response = await _dio.get<dynamic>(
      'https://passport.bilibili.com/x/passport-login/web/qrcode/generate',
    );
    final data = response.data;
    if (data is! Map || data['code'] != 0) {
      throw BiliException('二维码获取失败，稍后重试');
    }
    final payload = data['data'] as Map? ?? const <String, dynamic>{};
    final url = payload['url']?.toString() ?? '';
    final key = payload['qrcode_key']?.toString() ?? '';
    if (url.isEmpty || key.isEmpty) throw BiliException('二维码内容为空');
    return QrCodeInfo(url: url, key: key);
  }

  Future<QrPollResult> qrPoll(String key) async {
    final response = await _dio.get<dynamic>(
      'https://passport.bilibili.com/x/passport-login/web/qrcode/poll',
      queryParameters: <String, dynamic>{'qrcode_key': key},
    );
    final data = response.data;
    if (data is! Map) {
      return const QrPollResult(status: -1, message: '网络异常');
    }
    final payload = data['data'] as Map? ?? const <String, dynamic>{};
    final status = (payload['code'] as num?)?.toInt() ?? -1;

    String? cookieValue;
    if (status == 0) {
      // 登录成功时 Cookie 藏在响应的 set-cookie 里
      final rawList = response.headers.map['set-cookie'] ?? const <String>[];
      final pairs = <String>[];
      for (final raw in rawList) {
        final head = raw.split(';').first.trim();
        if (head.contains('=') && !head.startsWith('=')) pairs.add(head);
      }
      if (pairs.isNotEmpty) cookieValue = pairs.join('; ');
    }

    return QrPollResult(
      status: status,
      message: payload['message']?.toString() ?? '',
      cookie: cookieValue,
    );
  }

  /// 当前登录用户信息，未登录返回 null
  Future<Map<String, dynamic>?> navInfo() async {
    if ((cookie ?? '').isEmpty) return null;
    final response = await _dio.get<dynamic>('/x/web-interface/nav');
    final data = response.data;
    if (data is! Map) return null;
    final payload = data['data'];
    if (payload is! Map) return null;
    if (payload['isLogin'] != true) return null;
    final due = (payload['vipDueDate'] as num?)?.toInt() ?? 0;
    return <String, dynamic>{
      'mid': (payload['mid'] as num?)?.toInt() ?? 0,
      'uname': payload['uname']?.toString() ?? '',
      'face': _normalizeCover(payload['face']?.toString() ?? ''),
      'vip': payload['vipStatus'] == 1,
      // 到期日；0 表示从来没开过或者拿不到
      'vipDue': due > 0
          ? DateTime.fromMillisecondsSinceEpoch(due)
          : null,
    };
  }

  // ---------- 收藏夹 ----------

  /// 当前账号的收藏夹列表，需要登录
  Future<List<FavFolder>> favFolders() async {
    final info = await navInfo();
    final mid = (info?['mid'] as int?) ?? 0;
    if (mid == 0) throw BiliException('请先扫码登录 B 站账号');

    final response = await _dio.get<dynamic>(
      '/x/v3/fav/folder/created/list-all',
      queryParameters: <String, dynamic>{'up_mid': mid},
    );
    final data = response.data;
    if (data is! Map) throw BiliException('收藏夹接口返回异常');
    if (data['code'] != 0) {
      throw BiliException('读取收藏夹失败（${data['message'] ?? data['code']}）');
    }
    final list = (data['data'] as Map?)?['list'];
    if (list is! List) return <FavFolder>[];
    return list
        .whereType<Map>()
        .map((item) {
          return FavFolder(
            id: (item['id'] as num?)?.toInt() ?? 0,
            title: item['title']?.toString() ?? '未命名收藏夹',
            count: (item['media_count'] as num?)?.toInt() ?? 0,
          );
        })
        .where((f) => f.id != 0)
        .toList();
  }

  /// 收藏夹内容，一页 20 条
  Future<(List<SearchItem>, bool)> favItems(int mediaId, {int page = 1}) async {
    final response = await _dio.get<dynamic>(
      '/x/v3/fav/resource/list',
      queryParameters: <String, dynamic>{
        'media_id': mediaId,
        'pn': page,
        'ps': 20,
        'keyword': '',
        'order': 'mtime',
        'type': 0,
        'tid': 0,
        'platform': 'web',
      },
    );
    final data = response.data;
    if (data is! Map) throw BiliException('收藏夹内容返回异常');
    if (data['code'] != 0) {
      throw BiliException('读取收藏夹失败（${data['message'] ?? data['code']}）');
    }
    final payload = data['data'] as Map?;
    final medias = payload?['medias'];
    final hasMore = payload?['has_more'] == true;
    if (medias is! List) return (<SearchItem>[], false);

    final items = medias
        .whereType<Map>()
        .map((item) {
          final upper = item['upper'];
          final cnt = item['cnt_info'];
          return SearchItem(
            bvid: item['bvid']?.toString() ?? '',
            title: _cleanTitle(item['title']?.toString() ?? ''),
            author: (upper is Map ? upper['name']?.toString() : null) ?? '',
            cover: _normalizeCover(item['cover']?.toString() ?? ''),
            duration: (item['duration'] as num?)?.toInt() ?? 0,
            play: (cnt is Map ? (cnt['play'] as num?)?.toInt() : null) ?? 0,
          );
        })
        .where((e) => e.bvid.isNotEmpty)
        .toList();
    return (items, hasMore);
  }

  static int _parseDuration(String raw) {
    if (raw.isEmpty) return 0;
    final parts = raw.split(':');
    var seconds = 0;
    for (final part in parts) {
      seconds = seconds * 60 + (int.tryParse(part.trim()) ?? 0);
    }
    return seconds;
  }
}
