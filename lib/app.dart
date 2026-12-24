import 'package:material_ui/material_ui.dart';

import 'api/bili_api.dart';
import 'app_info.dart';
import 'audio/player_engine.dart';
import 'data/announce_store.dart';
import 'data/app_settings.dart';
import 'data/audition_store.dart';
import 'data/auth_store.dart';
import 'data/download_manager.dart';
import 'data/library_store.dart';
import 'data/playlist_store.dart';
import 'data/update_checker.dart';
import 'data/update_downloader.dart';
import 'pages/home_page.dart';
import 'pages/onboarding_page.dart';
import 'theme.dart';

/// 全局 Navigator 句柄。
///
/// 通知栏那条「正在下载」被点开时，原生没法把 BuildContext 传过来，
/// 只能靠这个 key 找到当前的导航栈，把下载面板推上去。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// 全局依赖入口。用 InheritedWidget 而不是引入状态管理库，
/// 让整个工程零额外概念，方便你以后自己改。
class AppScope extends InheritedWidget {
  final BiliApi api;
  final LibraryStore library;
  final PlaylistStore playlists;
  final AuditionStore audition;
  final AnnounceStore announce;
  final AppSettings settings;
  final AuthStore auth;
  final DownloadManager downloads;
  final PlayerEngine player;
  final UpdateChecker updates;
  final UpdateDownloader updateDownloader;

  const AppScope({
    super.key,
    required this.api,
    required this.library,
    required this.playlists,
    required this.audition,
    required this.announce,
    required this.settings,
    required this.auth,
    required this.downloads,
    required this.player,
    required this.updates,
    required this.updateDownloader,
    required super.child,
  });

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 没有挂到 widget 树上');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => false;
}

class BiliEchoApp extends StatefulWidget {
  final BiliApi api;
  final LibraryStore library;
  final PlaylistStore playlists;
  final AuditionStore audition;
  final AnnounceStore announce;
  final AppSettings settings;
  final AuthStore auth;
  final DownloadManager downloads;
  final PlayerEngine player;
  final UpdateChecker updates;
  final UpdateDownloader updateDownloader;

  const BiliEchoApp({
    super.key,
    required this.api,
    required this.library,
    required this.playlists,
    required this.audition,
    required this.announce,
    required this.settings,
    required this.auth,
    required this.downloads,
    required this.player,
    required this.updates,
    required this.updateDownloader,
  });

  @override
  State<BiliEchoApp> createState() => _BiliEchoAppState();
}

class _BiliEchoAppState extends State<BiliEchoApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 跟随系统时，系统切换深浅色要立刻反映到界面
  @override
  void didChangePlatformBrightness() {
    if (widget.settings.themeMode == 0) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // 设置变化时重建整棵树，主题色、深浅色、列表密度等才能立刻生效
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final theme = buildAppTheme(
          widget.settings.accent,
          widget.settings.effectiveBrightness,
          oled: widget.settings.oledBlack,
        );
        // theme 和 darkTheme 用同一份，避免 MaterialApp 按系统亮度覆盖我们的选择
        return AppScope(
          api: widget.api,
          library: widget.library,
          playlists: widget.playlists,
          audition: widget.audition,
          announce: widget.announce,
          settings: widget.settings,
          auth: widget.auth,
          downloads: widget.downloads,
          player: widget.player,
          updates: widget.updates,
          updateDownloader: widget.updateDownloader,
          child: MaterialApp(
            title: '千律',
            debugShowCheckedModeBanner: false,
            navigatorKey: appNavigatorKey,
            theme: theme,
            darkTheme: theme,
            themeMode: ThemeMode.system,
            // 两种情况才停在引导页：没同意过条款，或者引导内容出了新版。
            // 老用户只会因为版本号变高被拦一次，之后一路进主页。
            // 切 home 靠 settings 通知，整棵树重建一次。
            home: widget.settings.disclaimerAccepted &&
                    widget.settings.onboardingVersion >=
                        AppInfo.onboardingVersion
                ? const HomePage()
                : const OnboardingPage(),
          ),
        );
      },
    );
  }
}
