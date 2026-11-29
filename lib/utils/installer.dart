import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('cn.yokawa.biyin/system');

/// 调起系统安装器安装下载好的 apk。
///
/// 返回 null 表示已经拉起安装界面，返回字符串表示没成，内容是给用户看的原因。
/// 注意：这里只是「请求安装」，装不装由用户在系统弹窗里决定。
Future<String?> installApk(String path) async {
  try {
    await _channel.invokeMethod<void>('installApk', <String, dynamic>{
      'path': path,
    });
    return null;
  } on PlatformException catch (e) {
    return e.message ?? '调起安装器失败';
  } on MissingPluginException {
    return '这个版本不支持应用内安装';
  }
}
