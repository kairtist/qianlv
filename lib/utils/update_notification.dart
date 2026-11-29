import 'package:flutter/services.dart';

/// 更新下载的通知入口。
///
/// 下载本身在 Dart 侧跑（dio），原生只负责两件事：挂一条前台服务把进度
/// 画在通知栏上、以及接住通知的点击把它送回下载面板。
/// 这样用户关掉面板、切到别的应用，进度条还在。
const MethodChannel _channel = MethodChannel('cn.yokawa.biyin/update');

class UpdateNotification {
  const UpdateNotification._();

  /// 通知被点开时要执行的回到面板动作。由 [attach] 注入。
  static void Function()? _openPanel;

  /// 通知上那个「取消」要执行的动作。
  static void Function()? _cancel;

  /// 在 main 里调一次，注册原生回调。
  static void attach({
    required void Function() onOpenPanel,
    required void Function() onCancel,
  }) {
    _openPanel = onOpenPanel;
    _cancel = onCancel;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'openUpdatePanel':
          _openPanel?.call();
        case 'cancelUpdate':
          _cancel?.call();
      }
      return null;
    });
  }

  /// app 被「下载完成」那条通知拉起来时，问一下原生这次启动是为什么来的。
  ///
  /// 进程被杀之后重新进场，Dart 侧的 attach 回调根本来不及注册，
  /// 只能靠这个把意图捞回来。
  static Future<String?> consumePendingAction() async {
    try {
      return await _channel.invokeMethod<String>('consumePendingAction');
    } catch (_) {
      return null;
    }
  }

  /// 开一条前台服务，通知栏出现「正在下载」。
  static Future<void> start({
    required String fileName,
    required int total,
  }) async {
    try {
      await _channel.invokeMethod<void>('startUpdate', <String, dynamic>{
        'fileName': fileName,
        'total': total,
      });
    } catch (_) {
      // 通知没起来不影响下载本体，失败了就是没进度条而已
    }
  }

  /// 更新进度。调用方负责节流，这里不再做。
  static Future<void> progress(int received, int total) async {
    try {
      await _channel.invokeMethod<void>('updateProgress', <String, dynamic>{
        'received': received,
        'total': total,
      });
    } catch (_) {}
  }

  /// 下载完成。原生判断在前台就直接调安装器，在后台就发一条可点的通知。
  static Future<void> done(String path) async {
    try {
      await _channel.invokeMethod<void>('finishUpdate', <String, dynamic>{
        'path': path,
      });
    } catch (_) {}
  }

  /// 下载失败或用户取消，收掉通知。
  static Future<void> stop({String? message}) async {
    try {
      await _channel.invokeMethod<void>('stopUpdate', <String, dynamic>{
        'message': message,
      });
    } catch (_) {}
  }
}
