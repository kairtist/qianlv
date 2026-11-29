import 'package:audio_service/audio_service.dart';

/// 一首曲目的缓存状态
enum TrackStatus {
  /// 还没下载
  idle,

  /// 正在下载
  downloading,

  /// 已下载到本地，可以离线播放
  ready,

  /// 下载失败
  failed,
}

/// B 站一个分 P 对应的一首“歌”。
///
/// 关键设计：只保存 [fileName]（相对文件名），不保存绝对路径。
/// Android 上应用私有目录的绝对路径可能随系统版本或迁移变化，
/// 存相对文件名可以避免收藏列表一夜之间全部失效。
///
/// 命名规则（见 [displayTitle]）：多 P 视频的每一 P 都是独立的一首歌，
/// 不存在「合集」这一层结构，只是额外记住它来自哪个视频、是第几 P。
class Track {
  final String bvid;
  final int cid;

  /// 视频标题（单 P 视频就是这首歌的名字）
  final String title;

  /// 分 P 名。单 P 时为空字符串
  final String partTitle;

  /// 第几 P（B 站原始序号，从 1 开始）。单 P 为 0
  final int partIndex;

  final String author;
  final String cover;
  final int duration; // 秒
  final int addedAt; // 收藏时间，毫秒时间戳

  /// 用户自己起的名字。null 表示跟随自动规则
  String? customTitle;

  String? fileName;
  int fileSize;
  TrackStatus status;

  /// 这条缓存是从哪个音轨下来的（B 站 audio id，0 = 不知道）。
  /// 只用于在音质列表里勾出当前档，播放不依赖它。
  int audioId;

  Track({
    required this.bvid,
    required this.cid,
    required this.title,
    this.partTitle = '',
    this.partIndex = 0,
    required this.author,
    required this.cover,
    required this.duration,
    required this.addedAt,
    this.customTitle,
    this.fileName,
    this.fileSize = 0,
    this.status = TrackStatus.idle,
    this.audioId = 0,
  });

  /// 全应用唯一的曲目 id
  String get id => '$bvid-$cid';

  bool get isCached => status == TrackStatus.ready && fileName != null;

  bool get isMultiPart => partIndex > 0;

  /// 列表、播放页、通知栏显示的名字。
  ///
  /// 优先级：用户改过的名字 → 分 P 名（有信息量时）→ 视频标题（带 P 号）。
  /// 分 P 名经常是「P1」「第3集」「未命名」这类没信息量的东西，这时候
  /// 用它当标题只会让人分不清是哪首，所以退回视频标题。
  String get displayTitle {
    final custom = customTitle?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (!isMultiPart) return title;

    final part = partTitle.trim();
    if (_meaningful(part)) return part;
    return '$title（P$partIndex）';
  }

  /// 列表第二行：多 P 时把视频名带上，否则只显示 UP 主
  String get displaySubtitle {
    if (!isMultiPart) return author;
    if (displayTitle == title || displayTitle.startsWith('$title（')) {
      return author;
    }
    return '$title · $author';
  }

  /// 通知栏 / 锁屏用的标题，多 P 时补一个 P 号
  String get mediaTitle {
    if (!isMultiPart) return displayTitle;
    final mark = '(P$partIndex)';
    if (displayTitle.contains(mark)) return displayTitle;
    return '$displayTitle $mark';
  }

  /// 导出成文件时的名字（不含扩展名）
  String get exportName {
    if (!isMultiPart) return '$displayTitle - $author';
    return '$displayTitle - P$partIndex - $author';
  }

  /// 分 P 名是否有信息量。纯序号、纯「第 N 集」、与视频同名都算没有。
  static bool _meaningful(String part) {
    if (part.isEmpty || part == '未命名') return false;
    if (RegExp(r'^[Pp]?\s*\d+$').hasMatch(part)) return false;
    if (RegExp(r'^第\s*[\d一二三四五六七八九十百]+\s*[集期话章篇讲]?$').hasMatch(part)) {
      return false;
    }
    return true;
  }

  Duration get durationValue => Duration(seconds: duration);

  String get durationText {
    final d = durationValue;
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60);
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// 传给系统通知栏 / 锁屏的媒体信息
  MediaItem toMediaItem() => MediaItem(
    id: id,
    title: mediaTitle,
    artist: author,
    artUri: cover.isEmpty ? null : Uri.tryParse(cover),
    duration: durationValue,
    extras: {'bvid': bvid, 'cid': cid},
  );

  /// 改标题。传 null 或空串表示恢复自动名字。
  void rename(String? value) {
    final v = value?.trim();
    customTitle = (v == null || v.isEmpty) ? null : v;
  }

  Track copyWith({
    String? fileName,
    int? fileSize,
    TrackStatus? status,
    int? audioId,
  }) => Track(
    bvid: bvid,
    cid: cid,
    title: title,
    partTitle: partTitle,
    partIndex: partIndex,
    author: author,
    cover: cover,
    duration: duration,
    addedAt: addedAt,
    customTitle: customTitle,
    fileName: fileName ?? this.fileName,
    fileSize: fileSize ?? this.fileSize,
    status: status ?? this.status,
    audioId: audioId ?? this.audioId,
  );

  Map<String, dynamic> toJson() => {
    'bvid': bvid,
    'cid': cid,
    'title': title,
    'partTitle': partTitle,
    'partIndex': partIndex,
    'author': author,
    'cover': cover,
    'duration': duration,
    'addedAt': addedAt,
    'customTitle': customTitle,
    'fileName': fileName,
    'fileSize': fileSize,
    'status': status.index,
    'audioId': audioId,
  };

  factory Track.fromJson(Map<dynamic, dynamic> json) {
    final rawStatus = json['status'];
    final partIndex = (json['partIndex'] as num?)?.toInt() ?? 0;
    return Track(
      bvid: json['bvid'] as String? ?? '',
      cid: (json['cid'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '未命名',
      // 老数据没有 partTitle / partIndex：title 当时存的就是分 P 名，
      // partIndex 保持 0 就能让 displayTitle 原样返回 title，观感不变
      partTitle: json['partTitle'] as String? ?? '',
      partIndex: partIndex,
      author: json['author'] as String? ?? '',
      cover: json['cover'] as String? ?? '',
      duration: (json['duration'] as num?)?.toInt() ?? 0,
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
      customTitle: json['customTitle'] as String?,
      fileName: json['fileName'] as String?,
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      audioId: (json['audioId'] as num?)?.toInt() ?? 0,
      status:
          rawStatus is int &&
              rawStatus >= 0 &&
              rawStatus < TrackStatus.values.length
          ? TrackStatus.values[rawStatus]
          : TrackStatus.idle,
    );
  }
}
