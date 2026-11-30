import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../app_info.dart';
import 'disclaimer_page.dart';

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
  bool _agreed = false;
  bool _prefilled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefilled) return;
    _prefilled = true;
    // 老用户早就同意过条款，别让他在第三页重新签一次字。
    // 真正第一次装的人这里仍是 false，要从空白开始勾。
    _agreed = AppScope.of(context).settings.disclaimerAccepted;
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
                      onPageChanged: (int i) => setState(() => _index = i),
                      children: <Widget>[
                        const _CoverPage(),
                        const _FeaturePage(),
                        _TermsPage(
                          agreed: _agreed,
                          onAgreed: (bool v) => setState(() => _agreed = v),
                          onDone: _finish,
                        ),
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

/// 一条错峰入场：从 (dx,dy) 偏移处淡入并归位。
///
/// [start] / [end] 是整段动画里的时间占比，0~1。
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.animation,
    required this.child,
    this.dx = 0,
    this.dy = 12,
    this.start = 0,
    this.end = 1,
  });

  final Animation<double> animation;
  final Widget child;
  final double dx;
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
            offset: Offset(dx * (1 - v), dy * (1 - v)),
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

class _CoverPageState extends State<_CoverPage>
    with TickerProviderStateMixin {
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
    return Column(
      children: <Widget>[
        const Spacer(flex: 3),
        _Reveal(
          animation: _enter,
          dy: 16,
          end: 0.46,
          child: _icon(),
        ),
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
            final double v = const Interval(0.3, 0.62, curve: Curves.easeOutCubic)
                .transform(_enter.value)
                .clamp(0.0, 1.0);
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
            final double v = const Interval(0.66, 0.96, curve: Curves.easeInOut)
                .transform(_enter.value)
                .clamp(0.0, 1.0);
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
  }

  Widget _icon() {
    return SizedBox(
      width: 176,
      height: 176,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          AnimatedBuilder(
            animation: _breath,
            builder: (BuildContext context, Widget? _) {
              final double v =
                  Curves.easeInOut.transform(_breath.value.clamp(0.0, 1.0));
              return Container(
                width: 156 + 14 * v,
                height: 156 + 14 * v,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      _Onb.pink.withValues(alpha: 0.16 - 0.05 * v),
                      _Onb.pink.withValues(alpha: 0),
                    ],
                  ),
                ),
              );
            },
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Image.asset(
              'assets/about_icon.webp',
              width: 104,
              height: 104,
              fit: BoxFit.cover,
              errorBuilder: (BuildContext c, Object e, StackTrace? s) {
                return Container(
                  width: 104,
                  height: 104,
                  color: const Color(0x1AFB7299),
                  alignment: Alignment.center,
                  child: const Text(
                    '千',
                    style: TextStyle(fontSize: 40, color: _Onb.pink),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 第二页

class _FeaturePage extends StatefulWidget {
  const _FeaturePage();

  @override
  State<_FeaturePage> createState() => _FeaturePageState();
}

class _FeaturePageState extends State<_FeaturePage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );

  @override
  void initState() {
    super.initState();
    _enter.forward();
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

  @override
  Widget build(BuildContext context) {
    // 左右左：一组从外侧推进来，下一组从另一边，像翻卡片
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _row('搜索', '歌名 · UP 主 · BV 号 · 链接，都能认', -88, 0.00, 0.50),
          const SizedBox(height: 44),
          _row('播放', '128k / 192k / 320k / Hi-Res，随你挑', 88, 0.14, 0.64),
          const SizedBox(height: 44),
          _row('导出', '支持 m4a 与 mp3 两种格式', -88, 0.28, 0.78),
        ],
      ),
    );
  }

  Widget _row(
    String word,
    String note,
    double dx,
    double start,
    double end,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _Reveal(
          animation: _enter,
          dx: dx,
          dy: 0,
          start: start,
          end: end,
          child: Text(
            word,
            style: const TextStyle(
              fontSize: 31,
              height: 1.15,
              fontWeight: FontWeight.w600,
              letterSpacing: 5,
              color: Color(0xFFF3F3F6),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // 小字比大字晚一点、从下方浮上来：先喊出来，再低声解释
        _Reveal(
          animation: _enter,
          dy: 12,
          start: math.min(start + 0.10, 0.9),
          end: math.min(end + 0.12, 1),
          child: Text(
            note,
            style: const TextStyle(
              fontSize: 13,
              height: 1.6,
              letterSpacing: 0.4,
              color: Color(0x8CF3F3F6),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 第三页

class _TermsPage extends StatefulWidget {
  const _TermsPage({
    required this.agreed,
    required this.onAgreed,
    required this.onDone,
  });

  final bool agreed;
  final ValueChanged<bool> onAgreed;
  final VoidCallback onDone;

  @override
  State<_TermsPage> createState() => _TermsPageState();
}

class _TermsPageState extends State<_TermsPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _start() {
    if (!widget.agreed) {
      // 没勾就想走：抖一下，比弹一个提示框礼貌
      _shake.forward(from: 0);
      return;
    }
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 20, 32, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Spacer(flex: 2),
          const Text(
            '开始之前',
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w600,
              letterSpacing: 3,
              color: Color(0xFFF3F3F6),
            ),
          ),
          const SizedBox(height: 22),
          Container(width: 26, height: 1, color: const Color(0x2AF3F3F6)),
          const SizedBox(height: 26),
          const Text(
            '千律的音源全部来自 B 站，解析后只在本机播放，供个人学习与欣赏。',
            style: TextStyle(
              fontSize: 14,
              height: 1.8,
              color: Color(0xD9F3F3F6),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            '开发者没有服务器，也拿不到你的数据。Cookie、缓存、歌单都只存在这台手机上。',
            style: TextStyle(
              fontSize: 14,
              height: 1.8,
              color: Color(0xD9F3F3F6),
            ),
          ),
          const Spacer(flex: 3),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onAgreed(!widget.agreed),
            child: Row(
              children: <Widget>[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: widget.agreed
                        ? _Onb.pink
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: widget.agreed
                          ? _Onb.pink
                          : const Color(0x4DF3F3F6),
                      width: 1.4,
                    ),
                  ),
                  child: widget.agreed
                      ? const Icon(Icons.check_rounded,
                          size: 14, color: Colors.white)
                      : null,
                ),
                const SizedBox(width: 10),
                const Text(
                  '我已阅读并同意',
                  style: TextStyle(
                    fontSize: 13,
                    color: Color(0xB3F3F3F6),
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DisclaimerPage(readOnly: true),
                      ),
                    );
                  },
                  child: const Text(
                    '《用户协议》《免责声明》',
                    style: TextStyle(
                      fontSize: 13,
                      color: _Onb.pink,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          AnimatedBuilder(
            animation: _shake,
            builder: (BuildContext context, Widget? child) {
              final double t = _shake.value;
              final double dx = math.sin(t * math.pi * 3) * 4 * (1 - t);
              return Transform.translate(offset: Offset(dx, 0), child: child);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _start,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.agreed
                      ? _Onb.pink
                      : _Onb.pink.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Text(
                  '开始使用',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2,
                    color: widget.agreed
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => SystemNavigator.pop(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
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
          const SizedBox(height: 6),
          Center(
            child: Text(
              'v${AppInfo.version}',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1,
                color: Colors.white.withValues(alpha: 0.28),
              ),
            ),
          ),
        ],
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
