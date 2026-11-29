import 'package:flutter/services.dart';

/// 通知 / 锁屏控制的权限桥。
///
/// Android 13（API 33）起，`POST_NOTIFICATIONS` 属于运行时权限。清单里声明了
/// 不等于拿到了，用户没点过「允许」之前，系统会把前台服务的通知直接丢掉——
/// 表现就是「歌在放，但通知栏、锁屏什么都没有」。
class NotificationPermission {
  static const MethodChannel _channel = MethodChannel('cn.yokawa.biyin/system');

  /// 只在本次进程里问一次，避免每次播放都弹框骚扰
  static bool _asked = false;

  /// granted / denied / notRequired（Android 12 及以下不需要授权）
  static Future<String> status() async {
    try {
      return await _channel.invokeMethod<String>('notificationStatus') ??
          'notRequired';
    } catch (_) {
      return 'notRequired';
    }
  }

  /// 未授权时请求一次。返回是否拿到权限。
  static Future<bool> requestOnce() async {
    if (_asked) return (await status()) == 'granted';
    _asked = true;
    try {
      final ok = await _channel.invokeMethod<bool>('requestNotification');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 发一条测试通知，用来分辨「权限没给」和「播放没触发通知」
  static Future<void> sendTest() async {
    try {
      await _channel.invokeMethod<void>('testNotification');
    } catch (_) {}
  }

  /// 对照实验：发一条不用 MediaStyle 的普通三键通知
  static Future<void> sendPlainTest() async {
    try {
      await _channel.invokeMethod<void>('testPlainNotification');
    } catch (_) {}
  }

  /// 跳到系统的本应用通知设置页（权限被永久拒绝时只能走这条）
  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } catch (_) {
      // 老系统或厂商 ROM 打不开就算了，不是关键路径
    }
  }

  /// 诊断：读回当前所有通知的真实构成（actions 数、模板、服务状态）。
  /// 只在排查「有封面没按钮」这类机型差异时用。
  static Future<String> diagnose() async {
    try {
      return await _channel.invokeMethod<String>('diagNotifications') ??
          '拿不到数据';
    } catch (e) {
      return '诊断失败：$e';
    }
  }
}
