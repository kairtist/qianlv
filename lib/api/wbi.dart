import 'dart:convert';

import 'package:crypto/crypto.dart';

/// B 站 WBI 签名用的混淆表（固定值，来自网页端 JS）。
const List<int> _mixinKeyEncTab = <int>[
  46,
  47,
  18,
  2,
  53,
  8,
  23,
  32,
  15,
  50,
  10,
  31,
  58,
  3,
  45,
  35,
  27,
  43,
  5,
  49,
  33,
  9,
  42,
  19,
  29,
  28,
  14,
  39,
  12,
  38,
  41,
  13,
  37,
  48,
  7,
  16,
  24,
  55,
  40,
  61,
  26,
  17,
  0,
  1,
  60,
  51,
  30,
  4,
  22,
  25,
  54,
  21,
  56,
  59,
  6,
  63,
  57,
  62,
  11,
  36,
  20,
  34,
  44,
  52,
];

/// 从 `x/web-interface/nav` 拿到的两个 key，拼出 64 位 mixinKey。
class WbiKeys {
  final String imgKey;
  final String subKey;

  const WbiKeys(this.imgKey, this.subKey);

  /// 32 位签名盐
  String get mixinKey {
    final raw = imgKey + subKey;
    final buf = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buf.write(raw[_mixinKeyEncTab[i]]);
    }
    return buf.toString();
  }

  /// `https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png`
  /// → `7cd084941338484aae1ad9425b84077c`
  static String keyFromUrl(String url) {
    final name = url.split('/').last;
    final dot = name.indexOf('.');
    return dot == -1 ? name : name.substring(0, dot);
  }
}

/// 给请求参数“盖章”。返回包含 `wts` 和 `w_rid` 的新参数表。
Map<String, String> wbiSign(Map<String, dynamic> params, String mixinKey) {
  final signed = <String, String>{};
  params.forEach((key, value) => signed[key] = value.toString());
  signed['wts'] = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();

  final keys = signed.keys.toList()..sort();
  final buf = StringBuffer();
  for (final key in keys) {
    // 这几个字符必须从值里剔除，否则签名永远对不上
    final value = signed[key]!.replaceAll(RegExp(r"[!'()*]"), '');
    if (buf.isNotEmpty) buf.write('&');
    buf
      ..write(Uri.encodeComponent(key))
      ..write('=')
      ..write(Uri.encodeComponent(value));
  }

  signed['w_rid'] = md5.convert(utf8.encode('$buf$mixinKey')).toString();
  return signed;
}
