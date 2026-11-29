import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('cn.yokawa.biyin/system');

/// 把二维码图片铺进系统相册。
///
/// 为什么非得走相册：B 站「扫一扫」里的「从相册选择」只读系统媒体库，
/// 别的 app 塞过去的 content:// 它不认。所以先落进 Pictures/千律，
/// 再让用户在 B 站里挑这张图。
///
/// 返回 null 表示存好了，返回字符串就是给用户看的原因。
Future<String?> saveQrToGallery(Uint8List bytes, String name) async {
  try {
    await _channel.invokeMethod<void>('saveQr', <String, dynamic>{
      'bytes': bytes,
      'name': name,
    });
    return null;
  } on PlatformException catch (e) {
    return e.message ?? '存进相册失败';
  } on MissingPluginException {
    return '这个版本还不支持保存二维码';
  }
}

/// 拉起 B 站客户端。false 表示手机里没装。
Future<bool> openBiliApp() async {
  try {
    final bool? ok = await _channel.invokeMethod<bool>('openBili');
    return ok ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
