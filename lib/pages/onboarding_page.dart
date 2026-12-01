import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../app_info.dart';
import '../utils/browser.dart';

/// 首次启动的三页引导。
///
/// 第一页是名片，第二页讲能做什么，第三页把条款收进来签字。
/// 原来那个独立的免责页没有删，它变成「全文」，从第三页的书名号点进去看。
///
/// 整页固定深色底 + 粉色微光，不跟系统深浅色走——品牌页需要稳定，
/// 跟着系统变会在浅色模式下白得发空。
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final PageController _page = PageController();
  int _index = 0;

  /// 第三页的「请读一读」倒计时。从滑到这一页才开始数，
  /// 不是从启动开始——否则前两页看慢一点，到这儿就已经能点了。
  int _countdown = 5;
  Timer? _tick;
  bool _counting = false;

  void _startCountdown() {
    if (_counting || _countdown <= 0) return;
    _counting = true;
    _tick = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _countdown--);
      if (_countdown <= 0) {
        t.cancel();
        _counting = false;
      }
    });
  }

  /// 走完引导：既算同意条款，也记下「看过第几版」。
  void _finish() {
    final settings = AppScope.of(context).settings;
    settings.acceptDisclaimer();
    settings.markOnboardingSeen(AppInfo.onboardingVersion);
  }

  void _next() {
    if (_index >= 2) return;
    _page.nextPage(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 引导没走完就按返回，会退到一片空白，所以直接拦下
      canPop: false,
      child: Scaffold(
        backgroundColor: _Onb.bg,
        body: Stack(
          children: <Widget>[
            // 整屏的暖调只靠这一层：顶部粉色往下淡出，别的地方不加色
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Color(0x1AFB7299),
                        Color(0x05FB7299),
                        Color(0x00000000),
                      ],
                      stops: <double>[0, 0.34, 0.72],
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  Expanded(
                    child: PageView(
                      controller: _page,
                      onPageChanged: (int i) {
                        setState(() => _index = i);
                        if (i == 2) _startCountdown();
                      },
                      children: <Widget>[
                        const _CoverPage(),
                        _FeaturePage(active: _index == 1),
                        _TermsPage(countdown: _countdown, onDone: _finish),
                      ],
                    ),
                  ),
                  _BottomBar(index: _index, onNext: _next),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 引导页专用的一组颜色。不放进 AppColors：那是全局主题，
/// 引导页只在首次启动出现，不该反过来影响主界面的配色。
class _Onb {
  const _Onb._();

  static const Color bg = Color(0xFF0D0A0F);
  static const Color pink = Color(0xFFFB7299);
  static const Color textSoft = Color(0xB3F3F3F6);
}

/// 一条错峰入场：从下方 [dy] 处淡入并归位。
///
/// [start] / [end] 是整段动画里的时间占比，0~1。
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.animation,
    required this.child,
    this.dy = 12,
    this.start = 0,
    this.end = 1,
  });

  final Animation<double> animation;
  final Widget child;
  final double dy;
  final double start;
  final double end;

  @override
  Widget build(BuildContext context) {
    // 用 Interval 直接算，不建 CurvedAnimation：那个需要 dispose，放着不管会留监听
    final Interval span = Interval(start, end, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final double v = span.transform(animation.value).clamp(0.0, 1.0);
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, dy * (1 - v)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

// ---------------------------------------------------------------- 第一页

class _CoverPage extends StatefulWidget {
  const _CoverPage();

  @override
  State<_CoverPage> createState() => _CoverPageState();
}

class _CoverPageState extends State<_CoverPage> with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  /// 图标后面那圈光，慢慢呼吸。幅度很小，只是让黑不死。
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  @override
  void initState() {
    super.initState();
    _enter.forward();
    _breath.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 系统开了「减少动态效果」：直接跳到终态，别播
    if (MediaQuery.of(context).disableAnimations) {
      _enter.value = 1;
      _breath.stop();
      _breath.value = 0.5;
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 图标跟着屏高走。190 在 360×640 上刚好，到 320×568 那批老机器
    // 就会把下面几行挤出去，所以按比例缩，留个下限别小到看不清。
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double size = (c.maxHeight * 0.30).clamp(140.0, 190.0);
        return Column(
          children: <Widget>[
            const Spacer(flex: 3),
            _Reveal(animation: _enter, dy: 16, end: 0.46, child: _icon(size)),
            const SizedBox(height: 34),
            _Reveal(
              animation: _enter,
              dy: 10,
              start: 0.12,
              end: 0.56,
              child: const Text(
                '千律',
                style: TextStyle(
                  fontSize: 40,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 8,
                  color: Color(0xFFF3F3F6),
                ),
              ),
            ),
            const SizedBox(height: 18),
            // 那条粉色短线，从左画开
            AnimatedBuilder(
              animation: _enter,
              builder: (BuildContext context, Widget? _) {
                final double v = const Interval(
                  0.3,
                  0.62,
                  curve: Curves.easeOutCubic,
                ).transform(_enter.value).clamp(0.0, 1.0);
                return Container(
                  width: 40 * v,
                  height: 3,
                  decoration: BoxDecoration(
                    color: _Onb.pink,
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            _Reveal(
              animation: _enter,
              dy: 8,
              start: 0.44,
              end: 0.78,
              child: const Text(
                'Bilibili · 本地音乐播放器',
                style: TextStyle(
                  fontSize: 14,
                  letterSpacing: 0.6,
                  color: _Onb.textSoft,
                ),
              ),
            ),
            const Spacer(flex: 4),
            _Reveal(
              animation: _enter,
              dy: 8,
              start: 0.56,
              end: 0.9,
              child: const Text(
                '一律千篇，万曲归一',
                style: TextStyle(
                  fontSize: 22,
                  letterSpacing: 6,
                  fontWeight: FontWeight.w500,
                  color: Color(0xB3F3F3F6),
                ),
              ),
            ),
            const SizedBox(height: 30),
            AnimatedBuilder(
              animation: _enter,
              builder: (BuildContext context, Widget? _) {
                final double v = const Interval(
                  0.66,
                  0.96,
                  curve: Curves.easeInOut,
                ).transform(_enter.value).clamp(0.0, 1.0);
                return Container(
                  width: 120 * v,
                  height: 1,
                  color: const Color(0x14F3F3F6),
                );
              },
            ),
            const SizedBox(height: 14),
            _Reveal(
              animation: _enter,
              dy: 6,
              start: 0.78,
              end: 1,
              child: Text(
                AppInfo.author,
                style: const TextStyle(
                  fontSize: 13,
                  letterSpacing: 1.2,
                  color: Color(0x73F3F3F6),
                ),
              ),
            ),
            const SizedBox(height: 28),
          ],
        );
      },
    );
  }

  Widget _icon(double size) {
    return SizedBox(
      width: size + 44,
      height: size + 44,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedBuilder(
            animation: _breath,
            builder: (BuildContext context, Widget? _) {
              final double v = Curves.easeInOut.transform(
                _breath.value.clamp(0.0, 1.0),
              );
              return Container(
                width: size + 8 + 16 * v,
                height: size + 8 + 16 * v,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      _Onb.pink.withValues(alpha: 0.18 - 0.06 * v),
                      _Onb.pink.withValues(alpha: 0),
                    ],
                  ),
                ),
              );
            },
          ),
          // 描边压在图片外面那一圈，1px、三成透明度：
          // 深色底上刚够把白色卡片从背景里拎出来，凑近才看得出是粉的。
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(43),
              border: Border.all(
                color: _Onb.pink.withValues(alpha: 0.30),
                width: 1,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(1),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(42),
                child: Image.asset(
                  'assets/about_icon.webp',
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (BuildContext c, Object e, StackTrace? s) {
                    return Container(
                      width: size,
                      height: size,
                      color: const Color(0x1AFB7299),
                      alignment: Alignment.center,
                      child: const Text(
                        '千',
                        style: TextStyle(fontSize: 64, color: _Onb.pink),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 第二页

class _FeaturePage extends StatefulWidget {
  const _FeaturePage({required this.active});

  /// 停在这一页了吗。翻到这一页才从头演，不然动画在拖动途中就播完了，
  /// 等真正看到时只剩一个静止的背影。
  final bool active;

  @override
  State<_FeaturePage> createState() => _FeaturePageState();
}

class _FeaturePageState extends State<_FeaturePage>
    with SingleTickerProviderStateMixin {
  /// 整条时间线。拆成几个 controller 反而更难对齐，所以只留一个。
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  static const List<(String, String)> _items = <(String, String)>[
    ('搜索', '歌名 · UP 主 · BV 号 · 链接，都能认'),
    ('播放', '128k / 192k / 320k / Hi-Res，随你挑'),
    ('导出', '支持 m4a 与 mp3 两种格式'),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.active) _enter.forward();
  }

  @override
  void didUpdateWidget(covariant _FeaturePage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _enter.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) _enter.value = 1;
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  /// 把整段 0~1 切出一小块，再套曲线。写成函数是因为要切七八次。
  double _seg(double v, double a, double b, Curve curve) =>
      curve.transform(((v - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        // 人占上半屏，剩下的留给字。比例不能写死：320 宽的老机器上
        // 固定高度一定溢出，宁可让人小一点，也别把字挤没。
        final double personH = (c.maxHeight * 0.50).clamp(180.0, 400.0);
        final double size = math.min(
          personH,
          (c.maxWidth * 0.94).clamp(200.0, 380.0),
        );
        return Stack(
          children: <Widget>[
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: personH,
              child: Center(child: _person(size)),
            ),
            Positioned(
              top: personH + 6,
              left: 36,
              right: 36,
              bottom: 10,
              child: Align(
                alignment: Alignment.topLeft,
                // 小屏上三行加上间距会比剩下的高度还高。宁可整体缩一点，
                // 也别让「导出」那一行掉到屏幕外面去。
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topLeft,
                  child: SizedBox(width: c.maxWidth - 72, child: _texts()),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _person(double size) {
    return AnimatedBuilder(
      animation: _enter,
      builder: (BuildContext context, Widget? child) {
        final double v = _enter.value;
        final double tIn = _seg(v, 0.00, 0.35, Curves.easeOutCubic);
        final double tOut = _seg(v, 0.50, 0.66, Curves.easeInOutCubic);
        // 退场只降到 22%：再暗就和背景糊成一片，看不出是个人了
        final double opacity = (tIn * (1 - 0.78 * tOut)).clamp(0.0, 1.0);
        // 往后退是变小。变大等于凑到眼前来，方向反了。
        final double scale = 0.94 + 0.06 * tIn - 0.06 * tOut;
        final double dy = (1 - tIn) * 30 - tOut * 26;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: Image.asset(
        'assets/portrait.webp',
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }

  Widget _texts() {
    return AnimatedBuilder(
      animation: _enter,
      builder: (BuildContext context, Widget? _) {
        final double v = _enter.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int i = 0; i < _items.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 32),
              _row(i, v),
            ],
          ],
        );
      },
    );
  }

  /// 一行：大字先喊出来，小字晚半拍从下面浮上来。
  Widget _row(int i, double v) {
    // 0.56 起，每行错开 85ms 左右（0.085 × 2600）
    final double start = 0.56 + i * 0.085;
    // easeOutBack 会冲过头一点点，那一点回弹就是「弹出来」的手感
    final double p = _seg(v, start, start + 0.18, Curves.easeOutBack);
    return Transform.translate(
      offset: Offset(0, (1 - p) * 18),
      child: Opacity(
        opacity: p.clamp(0.0, 1.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _items[i].$1,
              style: const TextStyle(
                fontSize: 31,
                height: 1.15,
                fontWeight: FontWeight.w600,
                letterSpacing: 5,
                color: Color(0xFFF3F3F6),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _items[i].$2,
              style: const TextStyle(
                fontSize: 13,
                height: 1.6,
                letterSpacing: 0.4,
                color: Color(0x8CF3F3F6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 第三页

/// 第三页：条款就在这儿摊开，不跳页。
///
/// 以前是「勾选框 + 两个书名号」，可那两个书名号打开的是同一个页面、同一份文字——
/// 挂两块牌子开一个房间。现在正文直接摆出来，用「停够 5 秒」代替勾选：
/// 勾选是个主动动作，但没人真读；停留至少保证这些字在你眼前待过一会儿。
class _TermsPage extends StatelessWidget {
  const _TermsPage({required this.countdown, required this.onDone});

  /// 还剩几秒才能点「同意并开始」，0 表示已经可以点
  final int countdown;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final bool ready = countdown <= 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 18, 32, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '开始之前',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              letterSpacing: 3,
              color: Color(0xFFF3F3F6),
            ),
          ),
          const SizedBox(height: 16),
          Container(width: 26, height: 1, color: const Color(0x2AF3F3F6)),
          const SizedBox(height: 20),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _p('这个应用本身不含任何音频。'),
                  _p('它只是从你自己的 B 站账号里，把视频的声音取下来，存到这台手机上。'),
                  _p('开发者没有服务器，也拿不到你的数据。登录用的 Cookie、缓存、歌单都只存在本机，删掉应用就一起没了。'),
                  _p('取下来的内容，自己听就好。别拿去卖，也别再传给别人。'),
                  const SizedBox(height: 16),
                  Text(
                    '本应用为本地工具，不提供、不存储、不分发任何音视频内容。'
                    '所有内容均由使用者通过本人账号获取，并仅保存于其设备本地。'
                    '使用本应用产生的一切后果，由使用者自行承担。'
                    '若权利人认为本应用侵犯其合法权益，可通过项目仓库的 Issues 渠道联系，'
                    '我们将及时处理。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.8,
                      color: Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => openUrl(AppInfo.issuesUrl),
                    child: Text(
                      AppInfo.issuesUrl,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _Onb.pink.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // 停够之前是灰的，点不动；到点自己变实心
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: ready ? onDone : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ready ? _Onb.pink : _Onb.pink.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(
                ready ? '同意并开始' : '请读一读 · $countdown',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: ready ? 2 : 1,
                  color: ready
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.55),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => SystemNavigator.pop(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  '不同意',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.white.withValues(alpha: 0.38),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Center(
            child: Text(
              'v${AppInfo.version}',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1,
                color: Colors.white.withValues(alpha: 0.26),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _p(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13.5,
          height: 1.75,
          color: Color(0xD9F3F3F6),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 底部

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onNext});

  final int index;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 6, 24, 14),
      child: Row(
        children: <Widget>[
          // 指示点：当前那个拉长成胶囊
          Row(
            children: List<Widget>.generate(3, (int i) {
              final bool on = i == index;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                margin: const EdgeInsets.only(right: 6),
                width: on ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: on ? _Onb.pink : const Color(0x33F3F3F6),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
          const Spacer(),
          // 第三页有「开始使用」了，这个箭头就该消失，留着会抢主按钮
          AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: index < 2 ? 1 : 0,
            child: IgnorePointer(
              ignoring: index >= 2,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onNext,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _Onb.pink.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    size: 20,
                    color: _Onb.pink,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
