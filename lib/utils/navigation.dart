import 'package:material_ui/material_ui.dart';

/// 统一的页面推入动画：180ms 淡入 + 极轻微上浮。
///
/// 系统默认的 Material 转场是 300ms，而且退出时下层的按钮有一小段时间
/// 接不到点击，体感就是「刚退出来，点按钮没反应」。这里压短一半，
/// 并且退出用更快的 150ms，手感跟得上。
Future<T?> openPage<T>(BuildContext context, Widget page) {
  return Navigator.of(context).push<T>(
    PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.015),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}
