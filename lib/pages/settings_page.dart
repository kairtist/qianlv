import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../app_info.dart';
import '../data/app_settings.dart';
import '../data/update_checker.dart';
import '../theme.dart';
import '../utils/exporter.dart';
import '../utils/notification_permission.dart';
import '../utils/format.dart';
import '../utils/navigation.dart';
import '../widgets/fav_import_sheet.dart';
import '../widgets/quality_sheet.dart';
import '../widgets/update_sheet.dart';
import 'about_page.dart';
import 'login_page.dart';

/// 设置页。风格上刻意做减法：只有细线分隔和文字，不用卡片阴影和渐变。
///
/// 作为主页第三页嵌在 PageView 里，所以没有 Scaffold / AppBar。
class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.settings;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        s,
        scope.downloads,
        scope.library,
        scope.playlists,
        scope.auth,
        scope.updates,
      ]),
      builder: (context, _) {
        final bytes = scope.downloads.cachedBytes;
        final cached = scope.library.cached.length;

        return ListView(
          key: const PageStorageKey<String>('settings'),
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 130),
          children: <Widget>[
            // ---------- 账号 ----------
            const _GroupLabel('账号'),
            _Group(
              children: <Widget>[
                _Row(
                  title: scope.auth.isLogin
                      ? (scope.auth.uname.isEmpty ? '已登录' : scope.auth.uname)
                      : '未登录',
                  sub: scope.auth.isLogin
                      ? (scope.auth.isVip ? '大会员账号' : '普通账号')
                      : '扫码登录后可导入收藏夹',
                  leading: _AccountAvatar(
                    face: scope.auth.isLogin ? scope.auth.face : '',
                    vip: scope.auth.isLogin && scope.auth.isVip,
                  ),
                  onTap: () => openPage(context, const LoginPage()),
                ),
                const _Hairline(),
                _Row(
                  title: '导入收藏夹',
                  sub: scope.auth.isLogin ? '把 B 站收藏夹整个变成歌单' : '需要先登录',
                  onTap: () => showFavImportSheet(context),
                ),
              ],
            ),

            // ---------- 存储 ----------
            const _GroupLabel('存储'),
            _Group(
              children: <Widget>[
                _Row(
                  title: '已用空间',
                  value: formatBytes(bytes),
                  sub: '$cached 首已缓存到本地',
                ),
                const _Hairline(),
                _SegRow(
                  title: '缓存上限',
                  sub: s.cacheLimitMb == 0 ? '不限制，超过不自动清理' : '超出后自动删除最旧的缓存',
                  labels: const <String>['不限', '2G', '5G', '10G'],
                  value: _limitIndex(s.cacheLimitMb),
                  onSelect: (i) =>
                      s.setCacheLimitMb(<int>[0, 2048, 5120, 10240][i]),
                ),
                const _Hairline(),
                const _Row(title: '缓存位置', value: '应用私有目录', sub: '卸载 App 时一并清除'),
                const _Hairline(),
                _Row(
                  title: '导出音频',
                  sub: '复制已缓存的歌到自选文件夹，可选 m4a 或 mp3',
                  onTap: () => showExportFlow(context),
                ),
                const _Hairline(),
                _Row(
                  title: '清空全部缓存',
                  sub: '歌单保留，音频文件删除，需要重新缓存',
                  danger: true,
                  onTap: () => _confirmClear(context, scope, bytes),
                ),
              ],
            ),

            // ---------- 外观 ----------
            const _GroupLabel('外观'),
            _Group(
              children: <Widget>[
                _SegRow(
                  title: '明暗',
                  sub: '跟随系统或手动固定',
                  labels: const <String>['跟随系统', '深色', '浅色'],
                  value: s.themeMode,
                  onSelect: (i) => s.setThemeMode(i),
                ),
                const _Hairline(),
                _SwitchRow(
                  title: 'OLED 纯黑',
                  sub: '深色模式下背景用纯黑，可以和模糊背景叠加',
                  value: s.oledBlack,
                  onChanged: (v) => s.setOledBlack(v),
                ),
                const _Hairline(),
                _SwitchRow(
                  title: '详情页模糊背景',
                  sub: '用封面虚化铺底，看着像同一张卡片撑开了',
                  value: s.detailBlur,
                  onChanged: (v) => s.setDetailBlur(v),
                ),
                const _Hairline(),
                _AccentRow(
                  current: s.accentIndex,
                  onSelect: (i) => s.setAccentIndex(i),
                ),
                const _Hairline(),
                _SegRow(
                  title: '列表密度',
                  sub: '紧凑模式一屏能多放两首',
                  labels: const <String>['标准', '紧凑'],
                  value: s.compactList ? 1 : 0,
                  onSelect: (i) => s.setCompactList(i == 1),
                ),
                const _Hairline(),
                _SwitchRow(
                  title: '搜索历史',
                  sub: '关掉后不再记录，已有的也先藏起来',
                  value: s.searchHistoryEnabled,
                  onChanged: (v) => s.setSearchHistoryEnabled(v),
                ),
              ],
            ),

            // ---------- 下载 ----------
            const _GroupLabel('下载'),
            _Group(
              children: <Widget>[
                _SegRow(
                  title: '同时下载',
                  sub: '并发越高越快，也更耗流量',
                  labels: const <String>['1 首', '2 首', '3 首'],
                  value: s.concurrency - 1,
                  onSelect: (i) {
                    s.setConcurrency(i + 1);
                    scope.downloads.maxConcurrent = i + 1;
                  },
                ),
                const _Hairline(),
                _SwitchRow(
                  title: '加入即缓存',
                  sub: '关掉后只收藏，播放时才开始缓存',
                  value: s.autoCache,
                  onChanged: (v) => s.setAutoCache(v),
                ),
              ],
            ),

            // ---------- 播放 ----------
            const _GroupLabel('播放'),
            _Group(
              children: <Widget>[
                _Row(
                  title: '默认音质',
                  sub: '只影响之后新缓存的歌，已有的去播放页单独换',
                  value: s.audioQuality.tag,
                  onTap: () => showQualitySheet(
                    context,
                    api: scope.api,
                    current: s.audioQuality,
                    seconds: 240,
                    note: '新缓存的歌用这一档。已缓存的那首想换，点播放页顶上那行小字',
                    onPick: s.setAudioQuality,
                  ),
                ),
                const _VipLine(),
                const _Hairline(),
                _SwitchRow(
                  title: '接着上次播',
                  sub: '重新打开 App 时回到上次那首和那个位置，不自动出声',
                  value: s.resumeLast,
                  onChanged: (v) {
                    s.setResumeLast(v);
                    if (!v) s.clearLastPlayed();
                  },
                ),
                const _Hairline(),
                _NotifyRow(),
              ],
            ),

            // ---------- 关于 ----------
            const _GroupLabel('关于'),
            _Group(
              children: <Widget>[
                _Row(
                  title: '版本',
                  value: AppInfo.version,
                ),
                const _Hairline(),
                _Row(
                  title: '检查更新',
                  sub: scope.updates.hasUpdate
                      ? '新版本可以直接在这里下载安装'
                      : '有新版本时会直接下载安装包，不用开浏览器',
                  value: _updateValue(scope.updates),
                  valueColor: scope.updates.hasUpdate ? AppColors.accent : null,
                  onTap: () => _checkForUpdate(context, scope),
                ),
                const _Hairline(),
                _Row(
                  title: '关于软件',
                  sub: '用途、数据存放位置、免责说明',
                  onTap: () => openPage(context, const AboutPage()),
                ),
                const _Hairline(),
                _SwitchRow(
                  title: '自动检查更新',
                  sub: '每次打开应用都问一次 GitHub，有新版就直接弹窗问你',
                  value: s.autoCheckUpdate,
                  onChanged: s.setAutoCheckUpdate,
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        );
      },
    );
  }

  /// 检查更新那一行右侧的状态文字
  String _updateValue(UpdateChecker updates) {
    if (updates.checking) return '检查中…';
    if (updates.hasUpdate) return '有新版本 ${updates.latest}';
    if (updates.failed) return '没连上';
    return '已是最新';
  }

  Future<void> _checkForUpdate(BuildContext context, AppScope scope) async {
    final updates = scope.updates;
    await updates.check();
    if (!context.mounted) return;

    if (updates.hasUpdate) {
      await showUpdateSheet(
        context,
        checker: updates,
        downloader: scope.updateDownloader,
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(updates.failed ? '连不上 GitHub，换个网络再试一次' : '已经是最新的啦'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  int _limitIndex(int mb) {
    if (mb == 0) return 0;
    if (mb <= 2048) return 1;
    if (mb <= 5120) return 2;
    return 3;
  }

  Future<void> _confirmClear(
    BuildContext context,
    AppScope scope,
    int bytes,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('清空全部缓存？', style: AppText.sectionTitle),
        content: Text(
          '将释放 ${formatBytes(bytes)}，所有已下载的音频文件都会被删除，'
          '歌单和曲目信息保留。',
          style: AppText.caption.copyWith(height: 1.6),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空', style: TextStyle(color: Color(0xFFFF6B6B))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await scope.downloads.clearCache();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('缓存已清空')));
  }
}

// ---------- 通用组件 ----------

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
      child: Text(
        text,
        style: AppText.caption.copyWith(
          letterSpacing: 1.6,
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary.withValues(alpha: 0.8),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group({required this.children});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line, width: 1),
      ),
      child: Column(children: children),
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(height: 1, color: AppColors.line.withValues(alpha: 0.7)),
    );
  }
}

/// 音质下面那行小字：当前账号能不能用无损。
///
/// 不弹窗、不放图标，就一句话——它只是让人在「无损」旁边看到
/// 「我这号够不够」，而不是选完了才发现被悄悄换回 192k。
class _VipLine extends StatefulWidget {
  const _VipLine();

  @override
  State<_VipLine> createState() => _VipLineState();
}

class _VipLineState extends State<_VipLine> {
  String? _text;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    Map<String, dynamic>? nav;
    try {
      nav = await api.navInfo();
    } catch (_) {
      nav = null;
    }
    if (!mounted) return;
    setState(() {
      if (nav == null) {
        _text = '未登录 B 站账号，无损那一档拿不到';
        return;
      }
      final bool vip = nav['vip'] == true;
      final DateTime? due = nav['vipDue'] as DateTime?;
      if (vip && due != null) {
        final String d =
            '${due.year}-${due.month.toString().padLeft(2, '0')}-'
            '${due.day.toString().padLeft(2, '0')}';
        _text = '大会员 · $d 到期，可以用无损';
      } else if (vip) {
        _text = '大会员，可以用无损';
      } else {
        _text = '这个账号不是大会员，选无损会自动回退到 192k';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Text(
        _text!,
        style: AppText.caption.copyWith(
          fontSize: 11.5,
          height: 1.5,
          color: AppColors.textSecondary.withValues(alpha: 0.62),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String title;
  final String? value;
  final Color? valueColor;
  final String? sub;
  final Color? subColor;
  final bool danger;
  final Widget? leading;
  final VoidCallback? onTap;

  const _Row({
    required this.title,
    this.value,
    this.valueColor,
    this.sub,
    this.subColor,
    this.danger = false,
    this.leading,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: <Widget>[
          if (leading != null) ...<Widget>[leading!, const SizedBox(width: 13)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: AppText.trackTitle.copyWith(
                    color: danger ? const Color(0xFFFF6B6B) : null,
                  ),
                ),
                if (sub != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(sub!, style: AppText.caption.copyWith(color: subColor)),
                ],
              ],
            ),
          ),
          if (value != null)
            Text(
              value!,
              style: AppText.caption.copyWith(
                color: valueColor ??
                    AppColors.textPrimary.withValues(alpha: 0.8),
                fontSize: 13,
              ),
            ),
          if (onTap != null)
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textSecondary.withValues(alpha: 0.6),
            ),
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: content,
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String title;
  final String? sub;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppText.trackTitle),
                if (sub != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(sub!, style: AppText.caption),
                ],
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.accent,
            inactiveThumbColor: AppColors.textSecondary,
            inactiveTrackColor: AppColors.line,
          ),
        ],
      ),
    );
  }
}

/// 分段选择：标题 + 一行胶囊
class _SegRow extends StatelessWidget {
  final String title;
  final String? sub;
  final List<String> labels;
  final int value;
  final ValueChanged<int> onSelect;

  const _SegRow({
    required this.title,
    required this.labels,
    required this.value,
    required this.onSelect,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: AppText.trackTitle),
          if (sub != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(sub!, style: AppText.caption),
          ],
          const SizedBox(height: 10),
          Row(
            children: List<Widget>.generate(labels.length, (i) {
              final selected = i == value;
              return Padding(
                padding: EdgeInsets.only(right: i == labels.length - 1 ? 0 : 8),
                child: GestureDetector(
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.accent.withValues(alpha: 0.14)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected
                            ? AppColors.accent.withValues(alpha: 0.6)
                            : AppColors.line,
                      ),
                    ),
                    child: Text(
                      labels[i],
                      style: AppText.caption.copyWith(
                        fontSize: 12,
                        color: selected
                            ? AppColors.accent
                            : AppColors.textSecondary,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _AccentRow extends StatelessWidget {
  final int current;
  final ValueChanged<int> onSelect;

  const _AccentRow({required this.current, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('主题色', style: AppText.trackTitle),
          const SizedBox(height: 3),
          Text('只换强调色，不改底色', style: AppText.caption),
          const SizedBox(height: 12),
          Row(
            children: List<Widget>.generate(AppSettings.accents.length, (i) {
              final option = AppSettings.accents[i];
              final selected = i == current;
              return Padding(
                padding: const EdgeInsets.only(right: 12),
                child: GestureDetector(
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? option.color : Colors.transparent,
                        width: 1.6,
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: <Color>[option.color, option.alt],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                size: 14,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// 通知权限状态。Android 13+ 没授权的话，前台服务的通知会被系统丢掉，
/// 用户看到的就是「歌在放但通知栏空的」，这一行专门用来把这件事说清楚。
class _NotifyRow extends StatefulWidget {
  @override
  State<_NotifyRow> createState() => _NotifyRowState();
}

class _NotifyRowState extends State<_NotifyRow> {
  String _status = 'unknown';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await NotificationPermission.status();
    if (mounted) setState(() => _status = value);
  }

  Future<void> _onTap() async {
    if (_status == 'granted' || _status == 'notRequired') {
      await NotificationPermission.openSettings();
      return;
    }
    final ok = await NotificationPermission.requestOnce();
    if (!mounted) return;
    if (ok) {
      setState(() => _status = 'granted');
    } else {
      // 系统已经不再弹框（用户选过「不再询问」），只能引导去设置页
      await NotificationPermission.openSettings();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (String sub, Color color) = switch (_status) {
      'granted' => ('已开启，通知栏和锁屏可以控制播放', AppColors.textSecondary),
      'denied' => ('未授权，所以通知栏看不到播放控制 · 点这里开启', AppColors.accent),
      'notRequired' => ('当前系统无需额外授权', AppColors.textSecondary),
      _ => ('检查中…', AppColors.textSecondary),
    };
    return _Row(
      title: '通知与锁屏',
      sub: sub,
      value: _status == 'denied' ? '去开启' : null,
      onTap: _onTap,
      subColor: color,
    );
  }
}

/// 账号行左边的头像。未登录或有图加载失败时退回一个默认人形。
class _AccountAvatar extends StatelessWidget {
  final String face;
  final bool vip;

  const _AccountAvatar({required this.face, this.vip = false});

  @override
  Widget build(BuildContext context) {
    // B 站返回的地址可能是协议相对的 //i0.hdslb.com/...
    final url = face.startsWith('//')
        ? 'https:$face'
        : face.replaceFirst('http://', 'https://');

    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.surfaceHigh,
        border: Border.all(
          // 大会员给一圈金色，和 B 站自己的标识对上
          color: vip ? const Color(0xFFF0C05A) : AppColors.line,
          width: vip ? 1.6 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? Icon(Icons.person_rounded, size: 24, color: AppColors.textSecondary)
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              httpHeaders: const <String, String>{
                'Referer': 'https://www.bilibili.com/',
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
              },
              placeholder: (context, url) =>
                  ColoredBox(color: AppColors.surfaceHigh),
              errorWidget: (context, url, error) => Icon(
                Icons.person_rounded,
                size: 24,
                color: AppColors.textSecondary,
              ),
            ),
    );
  }
}
