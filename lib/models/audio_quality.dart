/// B 站音轨档位。
///
/// [audioId] 就是 dash.audio[].id：
/// 30251 = 无损 FLAC、30280 = 192k、30232 = 132k、30216 = 64k。
/// 0 表示「自动」——下载时按 192k > 132k > 64k 的顺序挑服务器真给了的那条。
///
/// 之所以不把「自动」直接当成 192k：B 站有些老投稿、直播回放只给 132k 或 64k，
/// 标「自动」比写死 192k 诚实。
///
/// 无损那档要大会员，登录态不对时服务器根本不下发 30251。所以「自动」永远
/// 不碰它——自动该是「谁都能拿到的最好那档」，不能因为账号状态让默认下载失败。
enum AudioQuality {
  auto(0, '自动', '自动', '服务器给什么就用什么，一般是 192k'),
  high(30280, '高', '192k', '192 kbps · AAC'),
  standard(30232, '标准', '132k', '132 kbps · AAC'),
  low(30216, '省流', '64k', '64 kbps · AAC'),
  lossless(30251, '无损', 'flac', 'FLAC 无损 · 需要大会员', requiresVip: true);

  const AudioQuality(
    this.audioId,
    this.label,
    this.tag,
    this.detail, {
    this.requiresVip = false,
  });

  final int audioId;

  /// 列表里的名字
  final String label;

  /// 设置页那一行右侧的短标记
  final String tag;

  final String detail;

  /// 要大会员才拿得动。拿不到时按 192k 回退，不会失败
  final bool requiresVip;

  /// 存盘用的扩展名。无损是 FLAC 容器，跟 AAC 的 m4a 不是一回事，
  /// 硬叫 .m4a 会让播放器按错误的容器去解。
  String get extension => this == lossless ? 'flac' : 'm4a';

  /// 列表显示顺序：好的在上，「自动」垫底。
  ///
  /// 跟枚举声明顺序分开写：[fromIndex] 拿下标存盘，新档只能往后追加，
  /// 不然老用户的设置会错位。显示顺序不受这个约束。
  static List<AudioQuality> get displayOrder => <AudioQuality>[
    lossless,
    high,
    standard,
    low,
    auto,
  ];

  /// 设置里存的是枚举下标，加档位时只能往后追加，不能插中间
  static AudioQuality fromIndex(int? index) =>
      index != null && index >= 0 && index < values.length
      ? values[index]
      : auto;

  static AudioQuality fromAudioId(int? id) {
    for (final quality in values) {
      if (quality.audioId == id) return quality;
    }
    return auto;
  }
}
