import 'package:flutter/services.dart';

/// 用系统浏览器打开链接。
///
/// 走原生 Intent，没有引 url_launcher——为了一个跳转多带 200KB 不划算。
/// 没有浏览器、或者系统拒绝时返回 false，调用方可以给个提示。
const MethodChannel _channel = MethodChannel('cn.yokawa.biyin/system');

Future<bool> openUrl(String url) async {
  if (url.isEmpty) return false;
  try {
    await _channel.invokeMethod<void>('openUrl', <String, dynamic>{'url': url});
    return true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
