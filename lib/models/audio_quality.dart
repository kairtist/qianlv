/// B 站音轨档位。
///
/// [audioId] 就是 dash.audio[].id：30280 = 192k、30232 = 132k、30216 = 64k。
/// 0 表示「自动」——下载时按 192k > 132k > 64k 的顺序挑服务器真给了的那条。
///
/// 之所以不把「自动」直接当成 192k：B 站有些老投稿、直播回放只给 132k 或 64k，
/// 标「自动」比写死 192k 诚实。
enum AudioQuality {
  auto(0, '自动', '自动', '服务器给什么就用什么，一般是 192k'),
  high(30280, '高', '192k', '192 kbps · AAC'),
  standard(30232, '标准', '132k', '132 kbps · AAC'),
  low(30216, '省流', '64k', '64 kbps · AAC');

  const AudioQuality(this.audioId, this.label, this.tag, this.detail);

  final int audioId;

  /// 列表里的名字
  final String label;

  /// 设置页那一行右侧的短标记
  final String tag;

  final String detail;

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
