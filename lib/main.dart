import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'api/bili_api.dart';
import 'app.dart';
import 'audio/audio_handler.dart';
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
import 'utils/update_notification.dart';
import 'widgets/star_prompt.dart';
import 'widgets/update_prompt.dart';
import 'widgets/update_sheet.dart';

/// 一次启动只问一次，避免「检查」和「缓存命中」两条路各弹一个窗
bool _updatePrompted = false;

/// 下载面板是否已经开着，防止通知连点叠出好几层
bool _panelOpen = false;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final api = BiliApi();

  final library = LibraryStore();
  await library.init();

  final playlists = PlaylistStore();
  await playlists.init();

  final audition = AuditionStore();
  await audition.init();

  final settings = AppSettings();
  await settings.init();
  await settings.recordAppOpen();

  final auth = AuthStore();
  await auth.init();
  // 恢复上次的登录态
  if (auth.isLogin) api.cookie = auth.cookie;

  final downloads = DownloadManager(
    api: api,
    library: library,
    audition: audition,
    settings: settings,
  );
  await downloads.init();
  downloads.maxConcurrent = settings.concurrency;

  final announce = AnnounceStore(settings);
  final updates = UpdateChecker(settings);
  final updateDownloader = UpdateDownloader(settings);

  final player = PlayerEngine(downloads: downloads)
    ..setAutoNext(true)
    ..setDefaultRepeatIndex(settings.defaultRepeat);

  // 通知栏 / 锁屏 / 控制中心的媒体会话。
  // 必须在这里（runApp 之前）初始化，Android 侧的前台服务要靠它拿状态。
  await AudioService.init(
    builder: () => BiyinAudioHandler(player),
    config: AudioServiceConfig(
      // 和 MainActivity.CHANNEL_ID 一致。渠道重要性一旦创建就改不了，
      // 所以每次大改都换新 ID（v2 → v3）。
      androidNotificationChannelId: 'cn.yokawa.biyin.channel.audio.v4',
      androidNotificationChannelName: '播放控制',
      androidNotificationChannelDescription: '在通知栏和锁屏上显示正在播放的音频',
      // 小图标必须是纯白剪影，用自适应启动图标会渲染成一块空白
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: false,
      androidShowNotificationBadge: false,
      androidNotificationClickStartsActivity: true,
      // 预先下载封面，不然通知卡片会先空一块
      preloadArtwork: true,
    ),
  );

  // 播放即缓存：切到一首还没下过的歌，就顺手存到本地
  String? autoCachedId;
  // 顺手把队列里的下一首也提前拉下来。自动下一首时本地已经有文件，
  // 就不用等网络，也不会出现「后台切歌完半天不出声」。
  String? prefetchedFor;
  Timer? prefetchTimer;
  player.addListener(() {
    final track = player.current;
    if (track == null) return;

    if (track.id != autoCachedId) {
      autoCachedId = track.id;
      // 切歌时顺手记一下，退出前不会丢
      settings.saveLastPlayed(track.id, 0);
      final latest = library.byId(track.id) ?? track;
      if (!latest.isCached && !downloads.isDownloading(latest.id)) {
        downloads.enqueue(latest).catchError((_) {});
      }
    }

    if (player.sourceLoaded &&
        prefetchedFor != track.id &&
        player.queue.length > 1) {
      prefetchedFor = track.id;
      prefetchTimer?.cancel();
      // 等几秒再拉，先让当前这首把带宽占住
      prefetchTimer = Timer(const Duration(seconds: 4), () {
        if (!player.sourceLoaded || player.queue.length < 2) return;
        final next = player.queue[(player.index + 1) % player.queue.length];
        final target = library.byId(next.id) ?? next;
        if (target.isCached || downloads.isDownloading(target.id)) return;
        downloads.enqueue(target).catchError((_) {});
      });
    }
  });

  // 记住播放位置：每 5 秒存一次就够了，不用跟着进度条每秒写盘
  Timer.periodic(const Duration(seconds: 5), (_) {
    if (!player.sourceLoaded) return;
    final track = player.current;
    if (track == null) return;
    settings.saveLastPlayed(track.id, player.position.inMilliseconds);
  });

  unawaited(player.setSpeed(settings.playSpeed));

  // 接着上次播：只把歌放回界面，不自动出声，用户按播放才继续
  if (settings.resumeLast) {
    final lastId = settings.lastTrackId;
    if (lastId != null) {
      final track = library.byId(lastId);
      if (track != null) {
        player.restoreLast(
          track,
          Duration(milliseconds: settings.lastPositionMs),
          from: library.all,
        );
      }
    }
  }

  // 通知栏那条下载进度被点开时，原生没法直接推一个 Flutter 页面，
  // 只能把话传回来，由这里找到导航栈再开面板。
  UpdateNotification.attach(
    onOpenPanel: () => _openUpdatePanel(updates, updateDownloader),
    onCancel: updateDownloader.cancel,
  );

  runApp(
    BiliEchoApp(
      api: api,
      library: library,
      playlists: playlists,
      audition: audition,
      announce: announce,
      settings: settings,
      auth: auth,
      downloads: downloads,
      player: player,
      updates: updates,
      updateDownloader: updateDownloader,
    ),
  );

  // 首屏出来之后再查新版：冷启动本来就要解码封面、恢复播放队列，
  // 再抢带宽会更慢。
  unawaited(
    Future<void>.delayed(const Duration(seconds: 2), () async {
      // app 是被通知点开的（可能进程刚重建），那就直接开下载面板
      final pending = await UpdateNotification.consumePendingAction();
      if (pending == 'openUpdatePanel') {
        _openUpdatePanel(updates, updateDownloader);
        return;
      }

      if (!settings.disclaimerAccepted) return;

      // 上一版下载的安装包已经装上了，顺手删掉，别每次更新都留 20MB 垃圾
      unawaited(updateDownloader.purgeInstalled());

      // 公告和更新检查各走各的：一个挂了不影响另一个
      unawaited(announce.refresh());

      await updates.checkOnLaunch();
      final promptedUpdate =
          await _maybePromptUpdate(updates, updateDownloader, settings);
      // 更新提示刚弹过就先不弹求 star 的，一天里别叠两个窗
      if (!promptedUpdate && shouldPromptStar(settings)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final ctx = appNavigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          await showStarPrompt(ctx, settings);
        }
      }
    }),
  );
}

/// 启动时问一句要不要更新。
///
/// 只有「真查到新版且没被忽略」才会弹；网络不通就静默过去，
/// 绝不能因为查不到更新卡在启动流程上。
Future<bool> _maybePromptUpdate(
  UpdateChecker updates,
  UpdateDownloader downloader,
  AppSettings settings,
) async {
  if (_updatePrompted) return false;
  if (!updates.shouldPrompt) return false;

  final ctx = appNavigatorKey.currentContext;
  if (ctx == null) return false;

  _updatePrompted = true;
  final choice = await showUpdatePrompt(ctx, checker: updates);

  if (choice == UpdateChoice.ignore) {
    final latest = updates.latest;
    if (latest != null) await settings.ignoreVersion(latest);
    return true;
  }

  if (choice == UpdateChoice.download) {
    _openUpdatePanel(updates, downloader);
  }
  return true;
}

/// 打开下载面板。已经开着就不再叠一层。
void _openUpdatePanel(UpdateChecker updates, UpdateDownloader downloader) {
  if (_panelOpen) return;
  final ctx = appNavigatorKey.currentContext;
  if (ctx == null) return;
  _panelOpen = true;
  showUpdateSheet(ctx, checker: updates, downloader: downloader)
      .whenComplete(() => _panelOpen = false);
}
