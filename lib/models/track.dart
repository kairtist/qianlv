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
class Track {
  final String bvid;
  final int cid;
  final String title;
  final String author;
  final String cover;
  final int duration; // 秒
  final int addedAt; // 收藏时间，毫秒时间戳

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
    required this.author,
    required this.cover,
    required this.duration,
    required this.addedAt,
    this.fileName,
    this.fileSize = 0,
    this.status = TrackStatus.idle,
    this.audioId = 0,
  });

  /// 全应用唯一的曲目 id
  String get id => '$bvid-$cid';

  bool get isCached => status == TrackStatus.ready && fileName != null;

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
    title: title,
    artist: author,
    artUri: cover.isEmpty ? null : Uri.tryParse(cover),
    duration: durationValue,
    extras: {'bvid': bvid, 'cid': cid},
  );

  Track copyWith({
    String? fileName,
    int? fileSize,
    TrackStatus? status,
    int? audioId,
  }) => Track(
        bvid: bvid,
        cid: cid,
        title: title,
        author: author,
        cover: cover,
        duration: duration,
        addedAt: addedAt,
        fileName: fileName ?? this.fileName,
        fileSize: fileSize ?? this.fileSize,
        status: status ?? this.status,
        audioId: audioId ?? this.audioId,
      );

  Map<String, dynamic> toJson() => {
    'bvid': bvid,
    'cid': cid,
    'title': title,
    'author': author,
    'cover': cover,
    'duration': duration,
    'addedAt': addedAt,
    'fileName': fileName,
    'fileSize': fileSize,
    'status': status.index,
    'audioId': audioId,
  };

  factory Track.fromJson(Map<dynamic, dynamic> json) {
    final rawStatus = json['status'];
    return Track(
      bvid: json['bvid'] as String? ?? '',
      cid: (json['cid'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '未命名',
      author: json['author'] as String? ?? '',
      cover: json['cover'] as String? ?? '',
      duration: (json['duration'] as num?)?.toInt() ?? 0,
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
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
