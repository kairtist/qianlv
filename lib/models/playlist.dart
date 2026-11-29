/// 一个歌单。
///
/// 设计取舍：歌单只存曲目 id 的有序列表，不复制曲目本身。
/// 这样同一首歌可以同时属于多个歌单，删掉歌单也不会动到音频库里的歌。
class Playlist {
  final String id;
  String name;

  /// 有序的曲目 id 列表，顺序就是用户看到的顺序
  List<String> trackIds;

  final int createdAt;

  Playlist({
    required this.id,
    required this.name,
    required this.createdAt,
    List<String>? trackIds,
  }) : trackIds = trackIds ?? <String>[];

  int get length => trackIds.length;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'trackIds': trackIds,
    'createdAt': createdAt,
  };

  factory Playlist.fromJson(Map<dynamic, dynamic> json) => Playlist(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '未命名歌单',
    createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
    trackIds:
        (json['trackIds'] as List?)?.map((e) => '$e').toList() ?? <String>[],
  );
}
