/// 搜索结果里的一条视频
class SearchItem {
  final String bvid;
  final String title;
  final String author;
  final String cover;

  /// 时长，秒
  final int duration;

  /// 播放量
  final int play;

  const SearchItem({
    required this.bvid,
    required this.title,
    required this.author,
    required this.cover,
    required this.duration,
    required this.play,
  });

  String get durationText {
    final h = duration ~/ 3600;
    final m = (duration % 3600) ~/ 60;
    final s = duration % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
  }

  String get playText {
    if (play >= 100000000) {
      return '${(play / 100000000).toStringAsFixed(1)} 亿';
    }
    if (play >= 10000) return '${(play / 10000).toStringAsFixed(1)} 万';
    return '$play';
  }
}

/// B 站收藏夹（用于整夹导入成歌单）
class FavFolder {
  final int id;
  final String title;
  final int count;

  const FavFolder({required this.id, required this.title, required this.count});
}

/// 一条评论（只读）
class BiliComment {
  final String user;
  final String avatar;
  final String message;
  final int like;
  final int ctime;

  const BiliComment({
    required this.user,
    required this.avatar,
    required this.message,
    required this.like,
    required this.ctime,
  });

  String get timeText {
    if (ctime <= 0) return '';
    final date = DateTime.fromMillisecondsSinceEpoch(ctime * 1000);
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }
}

/// 扫码登录的二维码信息
class QrCodeInfo {
  final String url;
  final String key;

  const QrCodeInfo({required this.url, required this.key});
}

/// 扫码轮询结果
class QrPollResult {
  /// 0 成功，86101 未扫码，86090 已扫码待确认，86038 二维码过期
  final int status;
  final String message;
  final String? cookie;

  const QrPollResult({
    required this.status,
    required this.message,
    this.cookie,
  });

  bool get success => status == 0;
  bool get expired => status == 86038;
  bool get waiting => status == 86101;
  bool get scanned => status == 86090;
}
