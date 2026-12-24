import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../models/audio_quality.dart';

/// 一个主题色预设
class AccentOption {
  final String name;
  final Color color;
  final Color alt;

  const AccentOption(this.name, this.color, this.alt);
}

/// 全部设置项。
///
/// 只放「真正会生效」的项，不做摆设开关。
class AppSettings extends ChangeNotifier {
  static const String _boxName = 'settings';

  static const List<AccentOption> accents = <AccentOption>[
    AccentOption('B站粉', Color(0xFFFB7299), Color(0xFF8B7BFF)),
    AccentOption('靛紫', Color(0xFF8B7BFF), Color(0xFF5B8DEF)),
    AccentOption('湖蓝', Color(0xFF4FC3F7), Color(0xFF5B8DEF)),
    AccentOption('薄荷', Color(0xFF4DD0A6), Color(0xFF4FC3F7)),
    AccentOption('暖橙', Color(0xFFFFB74D), Color(0xFFFF8A65)),
    AccentOption('朱红', Color(0xFFFF6B6B), Color(0xFFFB7299)),
  ];

  late final Box<dynamic> _box;

  Future<void> init() async {
    _box = await Hive.openBox<dynamic>(_boxName);
  }

  // ---------- 外观 ----------

  int get accentIndex =>
      (_box.get('accentIndex') as int?)?.clamp(0, accents.length - 1) ?? 0;

  AccentOption get accent => accents[accentIndex];

  Future<void> setAccentIndex(int value) async {
    await _box.put('accentIndex', value.clamp(0, accents.length - 1));
    notifyListeners();
  }

  /// 明暗模式：0 跟随系统 1 深色 2 浅色
  int get themeMode => (_box.get('themeMode') as int?)?.clamp(0, 2) ?? 0;

  Future<void> setThemeMode(int value) async {
    await _box.put('themeMode', value.clamp(0, 2));
    notifyListeners();
  }

  /// OLED 纯黑：深色模式下背景用 #000000，省电且更通透
  bool get oledBlack => _box.get('oledBlack') as bool? ?? false;

  Future<void> setOledBlack(bool value) async {
    await _box.put('oledBlack', value);
    notifyListeners();
  }

  /// 系统当前是否浅色（跟随系统时用）
  Brightness get platformBrightness =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  /// 实际生效的亮度
  Brightness get effectiveBrightness => switch (themeMode) {
    1 => Brightness.dark,
    2 => Brightness.light,
    _ => platformBrightness,
  };

  /// 紧凑列表：行高更小，一屏能放更多
  bool get compactList => _box.get('compactList') as bool? ?? false;

  Future<void> setCompactList(bool value) async {
    await _box.put('compactList', value);
    notifyListeners();
  }

  // ---------- 下载 ----------

  int get concurrency => (_box.get('concurrency') as int?)?.clamp(1, 3) ?? 2;

  Future<void> setConcurrency(int value) async {
    await _box.put('concurrency', value.clamp(1, 3));
    notifyListeners();
  }

  /// 加入音频库后立刻开始缓存
  bool get autoCache => _box.get('autoCache') as bool? ?? true;

  Future<void> setAutoCache(bool value) async {
    await _box.put('autoCache', value);
    notifyListeners();
  }

  /// 缓存上限，单位 MB。0 表示不限制。
  int get cacheLimitMb => (_box.get('cacheLimitMb') as int?) ?? 0;

  Future<void> setCacheLimitMb(int value) async {
    await _box.put('cacheLimitMb', value < 0 ? 0 : value);
    notifyListeners();
  }

  /// 超限时自动删除最旧的缓存，返回删掉的字节数
  int get cacheLimitBytes => cacheLimitMb * 1024 * 1024;

  /// 默认音质：AudioQuality 的枚举下标。
  /// 只影响「之后新缓存」的歌，不会回头把已有的全部重下一遍。
  AudioQuality get audioQuality => AudioQuality.fromIndex(
    _box.get('audioQuality') as int?,
  );

  Future<void> setAudioQuality(AudioQuality value) async {
    await _box.put('audioQuality', value.index);
    notifyListeners();
  }

  // ---------- 播放 ----------

  /// 0 顺序播放 1 单曲循环 2 随机
  int get defaultRepeat =>
      (_box.get('defaultRepeat') as int?)?.clamp(0, 2) ?? 0;

  Future<void> setDefaultRepeat(int value) async {
    await _box.put('defaultRepeat', value.clamp(0, 2));
    notifyListeners();
  }

  /// 耳机拔出时暂停
  bool get pauseOnUnplug => _box.get('pauseOnUnplug') as bool? ?? true;

  Future<void> setPauseOnUnplug(bool value) async {
    await _box.put('pauseOnUnplug', value);
    notifyListeners();
  }

  /// 详情页封面模糊背景。OLED 纯黑时会被强制关掉（见播放页）。
  bool get detailBlur => _box.get('detailBlur') as bool? ?? true;

  Future<void> setDetailBlur(bool value) async {
    await _box.put('detailBlur', value);
    notifyListeners();
  }

  /// 播放倍率，0.5 ~ 2.0
  double get playSpeed {
    final raw = (_box.get('playSpeed') as num?)?.toDouble() ?? 1.0;
    return raw.clamp(0.5, 2.0);
  }

  Future<void> setPlaySpeed(double value) async {
    await _box.put('playSpeed', value.clamp(0.5, 2.0));
    notifyListeners();
  }

  // ---------- 搜索历史 ----------

  static const int _historyMax = 12;

  /// 搜索历史开关。关掉之后不再记录，已有的也不显示（数据留着，回头打开还在）
  bool get searchHistoryEnabled =>
      _box.get('searchHistoryEnabled') as bool? ?? true;

  Future<void> setSearchHistoryEnabled(bool value) async {
    await _box.put('searchHistoryEnabled', value);
    notifyListeners();
  }

  List<String> get searchHistory {
    if (!searchHistoryEnabled) return <String>[];
    final raw = _box.get('searchHistory');
    if (raw is! List) return <String>[];
    return raw.map((e) => e.toString()).toList();
  }

  /// 记一条搜索词。重复的提到最前面，最多留 12 条。
  Future<void> pushSearchHistory(String keyword) async {
    if (!searchHistoryEnabled) return;
    final word = keyword.trim();
    if (word.isEmpty) return;
    final list = _rawHistory..remove(word);
    list.insert(0, word);
    if (list.length > _historyMax) list.removeRange(_historyMax, list.length);
    await _box.put('searchHistory', list);
    notifyListeners();
  }

  /// 不看开关的原始列表，内部用
  List<String> get _rawHistory {
    final raw = _box.get('searchHistory');
    if (raw is! List) return <String>[];
    return raw.map((e) => e.toString()).toList();
  }

  Future<void> removeSearchHistory(String keyword) async {
    final list = _rawHistory..remove(keyword);
    await _box.put('searchHistory', list);
    notifyListeners();
  }

  Future<void> clearSearchHistory() async {
    await _box.put('searchHistory', <String>[]);
    notifyListeners();
  }

  // ---------- 睡眠定时 ----------

  /// 上次用的分钟数，下次打开直接预填这个数
  int get sleepMinutes =>
      (_box.get('sleepMinutes') as int?)?.clamp(1, 600) ?? 30;

  Future<void> setSleepMinutes(int value) async {
    await _box.put('sleepMinutes', value.clamp(1, 600));
    notifyListeners();
  }

  // ---------- 上次播放 ----------

  String? get lastTrackId {
    final raw = _box.get('lastTrackId');
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  int get lastPositionMs => (_box.get('lastPositionMs') as num?)?.toInt() ?? 0;

  Future<void> saveLastPlayed(String? trackId, int positionMs) async {
    await _box.put('lastTrackId', trackId ?? '');
    await _box.put('lastPositionMs', positionMs);
  }

  /// 关掉「接着上次播」时清掉记录，下次启动就是干净的
  Future<void> clearLastPlayed() async {
    await _box.put('lastTrackId', '');
    await _box.put('lastPositionMs', 0);
  }

  /// 启动时是否恢复上次那首
  bool get resumeLast => _box.get('resumeLast') as bool? ?? true;

  Future<void> setResumeLast(bool value) async {
    await _box.put('resumeLast', value);
    notifyListeners();
  }

  // ---------- 免责声明 ----------

  /// 首次启动的「开始之前」是否点过「知道了」。
  /// 只有 true 才进主界面，没同意就一直是那一页。
  bool get disclaimerAccepted =>
      _box.get('disclaimerAccepted') as bool? ?? false;

  Future<void> acceptDisclaimer() async {
    await _box.put('disclaimerAccepted', true);
    notifyListeners();
  }

  // ---------- 引导页 ----------

  /// 已经看过第几版引导。0 表示一版都没看过。
  /// 启动时和 [AppInfo.onboardingVersion] 比，小了就再播一次。
  int get onboardingVersion => _box.get('onboardingVersion') as int? ?? 0;

  Future<void> markOnboardingSeen(int version) async {
    await _box.put('onboardingVersion', version);
    notifyListeners();
  }

  // ---------- 求 star ----------

  /// 首次打开的时间。null 表示还没记过（第一次启动）。
  DateTime? get firstOpenAt {
    final ms = (_box.get('firstOpenAt') as num?)?.toInt() ?? 0;
    return ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  int get openCount => (_box.get('openCount') as int?) ?? 0;

  /// 每次启动记一笔。第一次启动顺手记下首次打开时间。
  Future<void> recordAppOpen() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if ((_box.get('firstOpenAt') as num?) == null) {
      await _box.put('firstOpenAt', now);
    }
    await _box.put('openCount', openCount + 1);
  }

  bool get starDone => _box.get('starDone') as bool? ?? false;

  int get starRejectCount => (_box.get('starRejectCount') as int?) ?? 0;

  DateTime? get starLastRejectAt {
    final ms = (_box.get('starLastRejectAt') as num?)?.toInt() ?? 0;
    return ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> acceptStar() async {
    await _box.put('starDone', true);
    notifyListeners();
  }

  Future<void> rejectStar() async {
    await _box.put('starRejectCount', starRejectCount + 1);
    await _box.put(
      'starLastRejectAt',
      DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
  }

  // ---------- 公告 ----------

  /// 上一次成功拉到的公告原文（JSON）。拉不到时先用它顶着。
  String? get announceRaw => _box.get('announceRaw') as String?;

  Future<void> saveAnnounceRaw(String raw) async {
    await _box.put('announceRaw', raw);
    notifyListeners();
  }

  /// 已经关掉过的公告 id，别反复出现。
  List<String> get announceDismissed {
    final raw = _box.get('announceDismissed');
    if (raw is! List) return <String>[];
    return raw.map((e) => '$e').toList();
  }

  Future<void> dismissAnnounce(String id) async {
    final list = announceDismissed;
    if (list.contains(id)) return;
    list.add(id);
    if (list.length > 20) {
      list.removeRange(0, list.length - 20);
    }
    await _box.put('announceDismissed', list);
    notifyListeners();
  }

  // ---------- 更新检查 ----------

  /// 是否允许启动时自动查新版。关掉之后只有手动点才联网
  bool get autoCheckUpdate => _box.get('autoCheckUpdate') as bool? ?? true;

  Future<void> setAutoCheckUpdate(bool value) async {
    await _box.put('autoCheckUpdate', value);
    notifyListeners();
  }

  String? get latestVersion {
    final raw = _box.get('latestVersion');
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  DateTime? get updateCheckedAt {
    final ms = (_box.get('updateCheckedAt') as num?)?.toInt() ?? 0;
    return ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// 记一次检查结果。[version] 为 null 表示这次失败了，那就保留上一次
  /// 查到的版本号，只更新检查时间——总比把已知的新版号抹掉强。
  Future<void> saveUpdateCheck(String? version) async {
    if (version != null) await _box.put('latestVersion', version);
    await _box.put('updateCheckedAt', DateTime.now().millisecondsSinceEpoch);
  }

  /// 用户点了「忽略此版本」记下来的版本号。
  ///
  /// 只压住这一个版本：等服务器上的版本比它更高，自然就会重新提示，
  /// 所以这里不需要额外的清除逻辑。
  String? get ignoredVersion {
    final raw = _box.get('ignoredVersion');
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  Future<void> ignoreVersion(String version) async {
    await _box.put('ignoredVersion', version);
    notifyListeners();
  }

  /// 缓存的版本说明列表（JSON）。
  ///
  /// 启动时先读它，界面能立刻显示「更新了什么」，不用等网络来回。
  String? get updateNotes => _box.get('updateNotes') as String?;

  Future<void> saveUpdateNotes(String json) async {
    await _box.put('updateNotes', json);
  }

  /// 上一次下载成功的镜像前缀（空串是直连）。
  ///
  /// 下次下载优先用它，省掉一轮四个源的探测——那四个 HEAD 请求
  /// 在国内网络下也要花两三秒。
  String? get lastGoodMirror => _box.get('lastGoodMirror') as String?;

  Future<void> setLastGoodMirror(String prefix) async {
    await _box.put('lastGoodMirror', prefix);
  }

  // ---------- 备份 ----------

  /// 会被写进备份的设置键。
  ///
  /// 只收「用户调过、换台手机也还想保留」的项。上次播放位置、
  /// 免责声明是否同意、更新检查缓存都排除——导入一份旧备份，
  /// 不该让人重看引导，也不该把「已同意」这种一次性状态带过去。
  static const List<String> backupKeys = <String>[
    'accentIndex',
    'themeMode',
    'oledBlack',
    'compactList',
    'concurrency',
    'autoCache',
    'cacheLimitMb',
    'audioQuality',
    'defaultRepeat',
    'pauseOnUnplug',
    'detailBlur',
    'playSpeed',
    'searchHistoryEnabled',
    'searchHistory',
    'sleepMinutes',
    'resumeLast',
    'autoCheckUpdate',
  ];

  /// 导出当前设置（只取 [backupKeys] 里真正有值的）。
  Map<String, dynamic> exportBackup() {
    final data = <String, dynamic>{};
    for (final key in backupKeys) {
      final value = _box.get(key);
      if (value != null) data[key] = value;
    }
    return data;
  }

  /// 从备份写回设置，返回成功写入的项数。
  ///
  /// 逐项校验：类型不对、超出范围的值直接丢掉。宁可少恢复一项，
  /// 也不能让一份手改过的 json 把音质写成 99 档、把倍速写成 NaN。
  Future<int> importBackup(Map<String, dynamic> data) async {
    var applied = 0;
    for (final key in backupKeys) {
      final value = data[key];
      if (value == null) continue;

      Object? safe;
      if (key == 'accentIndex') {
        if (value is num) safe = value.toInt().clamp(0, accents.length - 1);
      } else if (key == 'themeMode') {
        if (value is num) safe = value.toInt().clamp(0, 2);
      } else if (key == 'concurrency') {
        if (value is num) safe = value.toInt().clamp(1, 3);
      } else if (key == 'cacheLimitMb') {
        if (value is num) safe = value.toInt() < 0 ? 0 : value.toInt();
      } else if (key == 'defaultRepeat') {
        if (value is num) safe = value.toInt().clamp(0, 2);
      } else if (key == 'playSpeed') {
        if (value is num) safe = value.toDouble().clamp(0.5, 2.0);
      } else if (key == 'sleepMinutes') {
        if (value is num) safe = value.toInt().clamp(1, 600);
      } else if (key == 'audioQuality') {
        if (value is num) safe = value.toInt().clamp(0, 2);
      } else if (key == 'searchHistory') {
        if (value is List) {
          safe = value.map((e) => '$e').take(_historyMax).toList();
        }
      } else if (value is bool || value is String) {
        safe = value;
      }
      if (safe == null) continue;
      await _box.put(key, safe);
      applied++;
    }
    if (applied > 0) notifyListeners();
    return applied;
  }
}
