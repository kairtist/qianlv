import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../audio/player_engine.dart';
import '../data/app_settings.dart';
import '../models/audio_quality.dart';
import '../models/track.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/cover_hero.dart';
import '../widgets/cover_image.dart';
import '../widgets/rename_dialog.dart';
import '../widgets/eq_bars.dart';
import '../widgets/gradient_button.dart';
import '../widgets/playlist_picker.dart';
import '../widgets/quality_sheet.dart';
import 'comment_page.dart';

Future<void> openPlayerPage(BuildContext context) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      // 透明路由：下滑退出时能看见下面的主界面，才有「把卡片按回去」的感觉
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) =>
          const PlayerPage(),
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
              begin: const Offset(0, 0.05),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage>
    with TickerProviderStateMixin {
  /// 拖动进度条时的临时值，避免每一帧都去 seek
  double? _dragValue;

  /// 切换播放模式后短暂显示的文字提示（借顶栏中间那条位置显示）
  String? _modeHint;
  Timer? _hintTimer;

  // ---------- 全屏手势 ----------
  //
  // 上一版是「拖动时 setState、松手再 setState 归零」，每帧都在重建整页，
  // 连高斯模糊背景都跟着重排一遍，所以手感发涩、边缘掉帧；
  // 松手后又把位移瞬移到 ±整屏再滑回来，方向还是反的，所以看着怪。
  //
  // 现在位移直接存在两个 unbounded controller 里（值就是像素），
  // 手势只写 value，松手交给弹簧；build 里只有包着 Transform 的那一层重建，
  // 页面主体的 widget 实例保持不变，Flutter 会跳过整棵子树的 rebuild。

  /// 横向：0 = 播放页，-屏宽 = 评论页
  late final AnimationController _dx = AnimationController.unbounded(
    vsync: this,
  );

  /// 纵向：负 = 往上推（切下一首），正 = 往下拉（退出）
  late final AnimationController _dy = AnimationController.unbounded(
    vsync: this,
  );

  Offset? _anchor;
  Offset _acc = Offset.zero;
  Offset _firstTouch = Offset.zero;
  _PanAxis? _axis;

  /// 封面 Hero 是否还开着。
  ///
  /// 进的时候要飞，**退出的时候不飞**——返回时整页淡出就够了，
  /// 再让封面缩回底部卡片会显得啰嗦。所以关页之前先把它摘掉，
  /// HeroController 就不会在 pop 时再安排一次飞行。
  bool _heroOn = true;
  bool _closing = false;

  /// 关页的唯一出口：先收 Hero，等这一帧画完，再真正 pop。
  ///
  /// 顺序不能反。反过来的话 Hero 已经开始飞了才被摘掉，
  /// 飞行的那一层会悬在半空然后突然消失。
  Future<void> _closePlayer() async {
    if (_closing) return;
    _closing = true;
    if (_heroOn) {
      setState(() => _heroOn = false);
      // 等这一帧画完，让 Hero 先从树上摘掉。
      // 超时只是兜底：万一这一帧没被调度，也不能把页面卡在这儿。
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 120),
        onTimeout: () {},
      );
    }
    if (!mounted) return;
    // 这里必须用 pop，不能用 maybePop。
    // canPop 是 false，maybePop 会被 PopScope 拦下来、回头再调一次本方法，
    // 而那时 _closing 已经是 true，直接 return —— 页面就永远关不掉了。
    Navigator.of(context).pop();
    _closing = false;
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _dx.dispose();
    _dy.dispose();
    super.dispose();
  }

  void _onPanStart(DragStartDetails details) {
    _dx.stop();
    _dy.stop();
    _anchor = details.globalPosition;
    _firstTouch = details.globalPosition;
    _acc = Offset.zero;
    _axis = null;
  }

  void _onPanUpdate(DragUpdateDetails details, Size screen) {
    final anchor = _anchor;
    if (anchor == null || _axis == _PanAxis.blocked) return;
    final delta = details.globalPosition - anchor;
    _anchor = details.globalPosition;

    if (_axis == null) {
      // 12dp 死区：手指刚落下那几帧的抖动不该带着页面跳
      _acc += delta;
      if (_acc.distance < 12) return;
      // 起手在屏幕左右边缘，整段让给系统返回手势
      if (_firstTouch.dx < 28 || _firstTouch.dx > screen.width - 28) {
        _axis = _PanAxis.blocked;
        return;
      }
      _axis = _acc.dx.abs() > _acc.dy.abs()
          ? _PanAxis.horizontal
          : _PanAxis.vertical;
      // 死区里攒的位移一并补上，手指走了多少页面就走多少
      _applyDrag(_acc, screen);
      _acc = Offset.zero;
      return;
    }
    _applyDrag(delta, screen);
  }

  void _applyDrag(Offset delta, Size screen) {
    switch (_axis) {
      case _PanAxis.horizontal:
        // 左滑进评论（-屏宽），右滑退出（+屏宽），两头都顶住
        _dx.value = (_dx.value + delta.dx).clamp(
          -screen.width,
          screen.width,
        );
      case _PanAxis.vertical:
        // 评论页开着的时候，竖向交给列表自己滚
        if (_dx.value < -1) return;
        _dy.value = (_dy.value + delta.dy).clamp(
          -screen.height,
          screen.height,
        );
      case _PanAxis.blocked:
      case null:
        return;
    }
  }

  void _onPanEnd(DragEndDetails details, Size screen, AppScope scope) {
    final v = details.velocity.pixelsPerSecond;
    final axis = _axis;
    _anchor = null;
    _axis = null;
    if (axis == null || axis == _PanAxis.blocked) return;

    if (axis == _PanAxis.horizontal) {
      // 用 0.2 秒的速度预测落点：轻扫一把也能翻过去，慢拖才看位移
      final projected = _dx.value + v.dx * 0.2;

      if (_dx.value <= -screen.width * 0.5) {
        // 停在评论页：往右划回去
        final back = projected > -screen.width * 0.5;
        if (back) HapticFeedback.selectionClick();
        _animateX(back ? 0.0 : -screen.width, screen.width);
        return;
      }

      if (projected < -screen.width * 0.45) {
        HapticFeedback.lightImpact();
        _animateX(-screen.width, screen.width);
        return;
      }
      if (projected > screen.width * 0.3) {
        HapticFeedback.lightImpact();
        _slideOut(screen);
        return;
      }
      _animateX(0.0, screen.width);
      return;
    }

    if (_dx.value < -1) return;

    final projected = _dy.value + v.dy * 0.2;

    // 往上：切下一首。三页一起走完再换，落定那一下位移归零，看不出接缝
    if (projected < -screen.height * 0.22) {
      if (scope.player.queue.length < 2) {
        _spring(_dy, v.dy);
        return;
      }
      HapticFeedback.lightImpact();
      _dy
          .animateTo(
            -screen.height,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          )
          .then<void>((_) {
            if (!mounted) return;
            scope.player.next();
            _dy.value = 0;
          });
      return;
    }

    // 往下：上一首。force 跳过「播过 3 秒先回开头」那条老规矩 ——
    // 手指往下拨是「翻回上一页」，没人期待在这里重播当前这首。
    if (projected > screen.height * 0.22) {
      if (scope.player.queue.length < 2) {
        _spring(_dy, v.dy);
        return;
      }
      HapticFeedback.lightImpact();
      _dy
          .animateTo(
            screen.height,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          )
          .then<void>((_) {
            if (!mounted) return;
            scope.player.previous(force: true);
            _dy.value = 0;
          });
      return;
    }

    _spring(_dy, v.dy);
  }

  /// 右滑到底：整页推出屏幕，左边露出主界面，推干净了再关页
  void _slideOut(Size screen) {
    _dx
        .animateTo(
          screen.width,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        )
        .then<void>((_) async {
          if (!mounted) return;
          if (_heroOn) {
            setState(() => _heroOn = false);
            await WidgetsBinding.instance.endOfFrame.timeout(
              const Duration(milliseconds: 120),
              onTimeout: () {},
            );
          }
          if (!mounted) return;
          Navigator.of(context).pop();
        });
  }

  void _animateX(double target, double width) {
    final remaining = (_dx.value - target).abs();
    if (remaining < 0.5) {
      _dx.value = target;
      return;
    }
    // 剩余距离越短收得越快，短促的一下不会慢吞吞
    final ms = (140 + 200 * (remaining / width).clamp(0.0, 1.0)).round();
    _dx.animateTo(
      target,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
    );
  }

  /// 没到阈值就弹回去。松手速度原样喂给弹簧，甩的方向会被接住
  Future<void> _spring(AnimationController c, double velocity) async {
    if (c.value.abs() < 0.5) {
      c.value = 0;
      return;
    }
    try {
      await c.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 420, damping: 36),
          c.value,
          0,
          velocity,
        ),
      );
    } on TickerCanceled {
      return;
    }
    if (mounted) c.value = 0;
  }

  void _openComments(double width) => _animateX(-width, width);
  void _closeComments(double width) => _animateX(0, width);

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        scope.player,
        scope.library,
        scope.downloads,
        scope.playlists,
        scope.settings,
      ]),
      builder: (context, _) {
        final track = scope.player.current;
        if (track == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(child: Text('没有正在播放的音频', style: AppText.caption)),
          );
        }
        final queue = scope.player.queue;
        final next = queue.length > 1
            ? queue[(scope.player.index + 1) % queue.length]
            : null;
        final prev = queue.length > 1
            ? queue[(scope.player.index - 1 + queue.length) % queue.length]
            : null;

        return PopScope(
          // 返回键先退评论页，再退播放页。canPop 恒 false，状态不跟着重建
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_dx.value < -1) {
              _closeComments(MediaQuery.sizeOf(context).width);
            } else {
              _closePlayer();
            }
          },
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: LayoutBuilder(
              builder: (context, constraints) {
                final screen = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );

                // 三层页面：下一首在下面、当前页在中间、评论页在右边。
                // 每层都用 AnimatedBuilder 只包一个 Transform ——
                // 里面的 child 是同一个 widget 实例，重建时 Flutter 直接跳过，
                // 所以拖动时真正被重绘的只有那一层位移矩阵。
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _onPanStart,
                  onPanUpdate: (d) => _onPanUpdate(d, screen),
                  onPanEnd: (d) => _onPanEnd(d, screen, scope),
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: <Widget>[
                      // 上一首：常驻在屏幕正上方，下滑时跟我们往下走
                      if (prev != null)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _dy,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(0, _dy.value - screen.height),
                              child: child,
                            ),
                            child: RepaintBoundary(
                              child: IgnorePointer(
                                child: _page(
                                  scope,
                                  prev,
                                  screen,
                                  reactive: false,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // 下一首：常驻在屏幕正下方，跟手指一起往上走。
                      // 提前建好，滑的那一刻不用现解码封面，第一帧就不会顿。
                      if (next != null)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _dy,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(0, _dy.value + screen.height),
                              child: child,
                            ),
                            child: RepaintBoundary(
                              child: IgnorePointer(
                                child: _page(
                                  scope,
                                  next,
                                  screen,
                                  reactive: false,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // 当前页
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: Listenable.merge(<Listenable>[_dx, _dy]),
                          builder: (context, child) => Transform.translate(
                            offset: Offset(_dx.value, _dy.value),
                            child: child,
                          ),
                          child: _page(
                            scope,
                            track,
                            screen,
                            reactive: true,
                          ),
                        ),
                      ),
                      // 评论页：从右边翻过来的一整页，和歌词页一个待遇
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: _dx,
                          builder: (context, child) => IgnorePointer(
                            // 停在屏幕外的时候别让它抢触摸。
                            // Stack 的 clip 只管画，不管 hitTest，不挡一下会截走点击。
                            ignoring: _dx.value > -0.5,
                            child: Transform.translate(
                              offset: Offset(_dx.value + screen.width, 0),
                              child: child,
                            ),
                          ),
                          child: CommentPage(
                            key: ValueKey<String>(track.bvid),
                            track: track,
                            // 手指一动才开始拉评论，别在打开播放页时就发请求
                            wake: _dx,
                            onClose: () => _closeComments(screen.width),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// 一整页的骨架。reactive 为 true 时才挂手势的淡出/缩放，
  /// 下一首那一页是静态的，挂上去只会白白多几次 saveLayer。
  Widget _page(
    AppScope scope,
    Track track,
    Size screen, {
    required bool reactive,
  }) {
    /// 上滑时文字和控件往后退，像退到焦外。整组只包一层 Opacity，
    /// 不像以前每个控件各包一层 —— 少四次 saveLayer。
    Widget group(List<Widget> children) {
      final column = Column(mainAxisSize: MainAxisSize.min, children: children);
      if (!reactive) return column;
      return AnimatedBuilder(
        animation: _dy,
        builder: (context, child) {
          final t = ((-_dy.value) / (screen.height * 0.22)).clamp(0.0, 1.0);
          return Opacity(
            opacity: (1 - t * 0.94).clamp(0.0, 1.0),
            child: child,
          );
        },
        child: column,
      );
    }

    Widget cover = _cover(track, hero: reactive && _heroOn);
    if (reactive) {
      // 封面是唯一不退的，上滑时反而轻轻放大
      cover = AnimatedBuilder(
        animation: _dy,
        builder: (context, child) {
          final t = ((-_dy.value) / (screen.height * 0.22)).clamp(0.0, 1.0);
          return Transform.scale(scale: 1 + t * 0.05, child: child);
        },
        child: cover,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _backdrop(
          track,
          scope.settings,
          screen,
          reactive: reactive,
        ),
        SafeArea(
          child: Column(
            children: <Widget>[
              // 歌名和 UP 主在顶部：整页是「标题 / 封面 / 控件」三层，
              // 封面以下的空白也就顺势收掉了
              group(<Widget>[
                _topBar(scope),
                const SizedBox(height: 2),
                _info(scope, track),
              ]),
              const Spacer(flex: 1),
              cover,
              const Spacer(flex: 1),
              group(<Widget>[
                _progress(scope, track),
                _controls(scope, track),
                _bottomBar(scope, track),
                const SizedBox(height: 24),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  /// 封面虚化背景。
  ///
  /// 和 OLED 纯黑不互斥：纯黑只决定底色，虚化叠在上面照常出效果。
  /// 详情页才用得到，那点亮度对续航的影响可以忽略。
  ///
  /// [reactive] 为 true 时，整层会跟着手指的位移收起来：
  /// - 模糊层随位移淡出（滑动时本来就看不见封面，留着只会糊成一片白）
  /// - 上面再叠一层随位移加深的纯色，让「离场」有重量
  /// 这样处理还有一个更实际的原因：`ImageFiltered` 在逐帧平移时，
  /// 模糊溢出的那一圈边缘会从「被裁掉的废料」变成可见的亮边，
  /// 这就是右滑返回时那道光。外面套 ClipRect 之后不会露，
  /// 淡出则是彻底不给它亮的机会。
  Widget _backdrop(
    Track track,
    AppSettings settings,
    Size screen, {
    required bool reactive,
  }) {
    // 老数据里可能存的是 http 或协议相对地址，统一成 https，
    // 否则 Android 9+ 直接拒绝明文请求，背景就只剩一块纯黑
    final coverUrl = track.cover.startsWith('//')
        ? 'https:${track.cover}'
        : track.cover.replaceFirst('http://', 'https://');
    final showBlur = settings.detailBlur && coverUrl.isNotEmpty;
    final double blurAlpha = AppColors.isLight ? 0.55 : 0.85;

    // 模糊层提前建好，位移时只换外层的透明度，不重建这棵子树
    final Widget? blurLayer = showBlur
        ? ClipRect(
            // 放大一点再模糊，否则高斯模糊会把四边糊成透明，露出底下的纯黑
            child: Transform.scale(
              scale: 1.25,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                child: CachedNetworkImage(
                  imageUrl: coverUrl,
                  fit: BoxFit.cover,
                  httpHeaders: const <String, String>{
                    'Referer': 'https://www.bilibili.com/',
                    'User-Agent':
                        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
                  },
                  errorWidget: (context, url, error) =>
                      ColoredBox(color: AppColors.bg),
                ),
              ),
            ),
          )
        : null;

    Widget build(double t) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: AppColors.bg),
          if (blurLayer != null)
            Opacity(
              opacity: (blurAlpha * (1 - t)).clamp(0.0, 1.0),
              child: blurLayer,
            ),
          // 有模糊的时候渐变要透一些，只在文字区域压暗，别把颜色全盖死
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: showBlur ? kPlayerBackdropBlurred : kPlayerBackdrop,
            ),
          ),
          // 离场时的压暗层。和位移同一条曲线，拖多少暗多少，撒手跟着回弹
          if (t > 0)
            ColoredBox(
              color: AppColors.bg.withValues(alpha: (0.92 * t).clamp(0.0, 1.0)),
            ),
        ],
      );
    }

    // 背景单独成层：界面每秒刷新（进度、定时倒计时）时不会带着模糊重算
    if (!reactive) {
      return Positioned.fill(
        child: RepaintBoundary(child: build(0)),
      );
    }

    return Positioned.fill(
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_dx, _dy]),
        builder: (BuildContext context, Widget? _) {
          final double tx = (_dx.value.abs() / screen.width).clamp(0.0, 1.0);
          final double ty = (_dy.value.abs() / screen.height).clamp(0.0, 1.0);
          return RepaintBoundary(child: build(math.max(tx, ty)));
        },
      ),
    );
  }

  Widget _topBar(AppScope scope) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: _closePlayer,
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 30,
              color: AppColors.textPrimary,
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 26,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _modeHint == null
                      ? _qualityChip(scope)
                      : Text(
                          _modeHint!,
                          key: ValueKey<String>(_modeHint!),
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w600,
                            color: AppColors.accent,
                          ),
                        ),
                ),
              ),
            ),
          ),
          _SpeedButton(
            speed: scope.player.speed,
            onTap: () => _showSpeedSheet(scope),
          ),
          const SizedBox(width: 2),
          _SmallControl(
            icon: Icons.mode_comment_outlined,
            size: 21,
            // 和左滑一样，翻到评论那一页去
            onTap: () =>
                _openComments(MediaQuery.sizeOf(context).width),
          ),
        ],
      ),
    );
  }

  Widget _cover(Track track, {required bool hero}) {
    final width = MediaQuery.sizeOf(context).width;
    // 歌名挪走之后，封面可以多吃掉两侧各一截留白
    final size = (width - 72).clamp(170.0, 380.0);

    final Widget card = Container(
      width: size,
      height: size * 3 / 4,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(
              alpha: AppColors.isLight ? 0.14 : 0.5,
            ),
            blurRadius: 40,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: CoverImage(url: track.cover, size: size * 3 / 4, radius: 28),
    );

    // 曾经这里有一个 0.94 → 1 的入场缩放。现在改由 Hero 从底部卡片
    // 直接飞上来，再补一次缩放会「到位又被缩一下」，所以只留 Hero。
    // 上一首 / 下一首那两页不挂：同帧多个相同 tag 会直接抛异常。
    if (!hero) return card;
    return CoverHero(track: track, child: card);
  }

  Widget _info(AppScope scope, Track track) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // 歌名两行也放不下的情况不少（尤其是带【】后缀的），点一下看全的
      onTap: () => _showInfoSheet(scope, track),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),
        child: Column(
          children: <Widget>[
            // 固定两行高度、文字贴底：切歌时一行/两行来回变，
            // 封面和下方控件的位置也不会跳
            SizedBox(
              height: 60,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Text(
                  track.displayTitle,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.playerTitle,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              track.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.playerArtist,
            ),
          ],
        ),
      ),
    );
  }

  /// 点歌名弹出的详情面板：完整标题 + 复制 BV 号
  void _showInfoSheet(AppScope scope, Track track) {
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Center(child: SheetHandle()),
                  Text(
                    track.displayTitle,
                    style: AppText.playerTitle.copyWith(
                      fontSize: 19,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _InfoRow(label: 'UP 主', value: track.author),
                  _InfoRow(label: '时长', value: track.durationText),
                  _InfoRow(
                    label: '音质',
                    value: track.isCached
                        ? bitrateText(track.fileSize, track.duration)
                        : '还没缓存',
                    trailing: Icons.expand_more_rounded,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      // 等详情面板收完再弹音质，两个 sheet 叠在一起会闪
                      Future<void>.delayed(
                        const Duration(milliseconds: 180),
                        () {
                          if (mounted) _showQualitySheet(scope, track);
                        },
                      );
                    },
                  ),
                  _InfoRow(
                    label: '状态',
                    value: track.isCached
                        ? '已缓存 · ${formatBytes(track.fileSize)}'
                        : '还没缓存到本地',
                  ),
                  _InfoRow(
                    label: '重命名',
                    value: '改成自己顺口的名字',
                    trailing: Icons.edit_rounded,
                    onTap: () async {
                      final messenger2 = ScaffoldMessenger.of(context);
                      Navigator.pop(sheetContext);
                      final value = await showRenameDialog(context, track);
                      if (value == null) return;
                      final fresh = scope.library.byId(track.id);
                      if (fresh == null) return;
                      fresh.rename(value);
                      await scope.library.put(fresh);
                      scope.player.replaceCurrent(fresh);
                      messenger2.showSnackBar(
                        SnackBar(
                          content: Text(
                            value.isEmpty ? '已恢复自动名字' : '已改名为「${fresh.displayTitle}」',
                          ),
                        ),
                      );
                    },
                  ),
                  _InfoRow(
                    label: 'BV 号',
                    value: track.bvid,
                    trailing: Icons.copy_rounded,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: track.bvid));
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('BV 号已复制'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _progress(AppScope scope, Track track) {
    return StreamBuilder<Duration>(
      stream: scope.player.positionStream,
      builder: (context, snapshot) {
        final total = scope.player.duration ?? track.durationValue;
        final maxValue = total.inMilliseconds <= 0
            ? 1.0
            : total.inMilliseconds.toDouble();
        final rawPosition = snapshot.data ?? Duration.zero;
        final value = (_dragValue ?? rawPosition.inMilliseconds.toDouble())
            .clamp(0.0, maxValue);

        return Column(
          children: <Widget>[
            Slider(
              value: value,
              max: maxValue,
              onChanged: (v) => setState(() => _dragValue = v),
              onChangeEnd: (v) {
                scope.player.seek(Duration(milliseconds: v.round()));
                setState(() => _dragValue = null);
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    formatPosition(Duration(milliseconds: value.round())),
                    style: AppText.caption,
                  ),
                  Text(formatPosition(total), style: AppText.caption),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// 控制行只剩三个键：上一 · 播放 · 下一
  Widget _controls(AppScope scope, Track track) {
    final player = scope.player;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: <Widget>[
          _SmallControl(
            icon: Icons.skip_previous_rounded,
            size: 34,
            onTap: player.previous,
          ),
          _BigPlay(
            playing: player.isPlaying,
            loading: player.loading,
            onTap: player.toggle,
          ),
          _SmallControl(
            icon: Icons.skip_next_rounded,
            size: 34,
            onTap: player.next,
          ),
        ],
      ),
    );
  }

  /// 底行：循环模式 · 定时 · 队列 · 歌单（评论挪到顶栏右上角了）
  Widget _bottomBar(AppScope scope, Track track) {
    final player = scope.player;
    final mode = player.playMode;
    final modeIcon = switch (mode) {
      PlayerPlayMode.one => Icons.repeat_one_rounded,
      PlayerPlayMode.shuffle => Icons.shuffle_rounded,
      PlayerPlayMode.sequence => Icons.repeat_rounded,
    };
    final inAnyPlaylist = scope.playlists.playlistIdsOf(track.id).isNotEmpty;
    final sleep = player.sleepActive;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: <Widget>[
          _SmallControl(
            icon: modeIcon,
            size: 24,
            active: mode != PlayerPlayMode.sequence,
            onTap: () {
              player.cyclePlayMode();
              _showModeHint(switch (player.playMode) {
                PlayerPlayMode.one => '单曲循环',
                PlayerPlayMode.shuffle => '随机播放',
                PlayerPlayMode.sequence => '列表循环',
              });
            },
          ),
          _SmallControl(
            icon: sleep ? Icons.bedtime_rounded : Icons.bedtime_outlined,
            size: 24,
            active: sleep,
            onTap: () => _showSleepSheet(scope),
          ),
          _SmallControl(
            icon: Icons.queue_music_rounded,
            size: 24,
            onTap: () => _showQueue(scope),
          ),
          _SmallControl(
            icon: inAnyPlaylist
                ? Icons.playlist_add_check_rounded
                : Icons.playlist_add_rounded,
            size: 24,
            active: inAnyPlaylist,
            onTap: () =>
                showPlaylistPicker(context, trackIds: <String>[track.id]),
          ),
        ],
      ),
    );
  }

  /// 切播放模式后 1.2 秒把提示收起来
  void _showModeHint(String text) {
    _hintTimer?.cancel();
    setState(() => _modeHint = text);
    _hintTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _modeHint = null);
    });
  }

  /// 顶栏中间那行小字。它一直是写死的「192kbps」，现在改成读真实文件：
  /// 顺手补上点击换音质——位置本来就在，不多占一点界面。
  Widget _qualityChip(AppScope scope) {
    final track = scope.player.current;
    final switching = scope.player.switchingQuality;
    final loading = scope.player.loading;
    // 切到一首还没缓存的歌时，这里如实说「正在缓存 32%」，
    // 不然顶栏还挂着上一首的码率，跟屏幕上换掉的封面互相打脸。
    final text = switching
        ? '正在换音质…'
        : loading
        ? '正在缓存 ${(scope.player.cacheProgress * 100).round()}%'
        : (track != null && track.isCached
              ? bitrateText(track.fileSize, track.duration)
              : 'AAC');

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: track == null ? null : () => _showQualitySheet(scope, track),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Text(
                  text,
                  key: ValueKey<String>(text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w600,
                    color: switching
                        ? AppColors.accent
                        : AppColors.textSecondary.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.expand_more_rounded,
              size: 15,
              color: AppColors.textSecondary.withValues(alpha: 0.65),
            ),
          ],
        ),
      ),
    );
  }

  void _showQualitySheet(AppScope scope, Track track) {
    showQualitySheet(
      context,
      api: scope.api,
      current: AudioQuality.fromAudioId(track.audioId),
      bvid: track.bvid,
      cid: track.cid,
      seconds: track.duration,
      onPick: (quality) => scope.player.switchQuality(quality),
    );
  }

  void _showSpeedSheet(AppScope scope) {
    const options = <double>[0.75, 1.0, 1.25, 1.5, 2.0];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ListenableBuilder(
            listenable: scope.player,
            builder: (context, _) {
              final current = scope.player.speed;
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Center(child: SheetHandle()),
                    Text('播放倍率', style: AppText.sectionTitle),
                    const SizedBox(height: 4),
                    Text('有声书和播客用得上，听歌一般不用动', style: AppText.caption),
                    const SizedBox(height: 8),
                    for (final v in options)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _speedLabel(v),
                          style: AppText.trackTitle.copyWith(
                            color: (current - v).abs() < 0.01
                                ? AppColors.accent
                                : AppColors.textPrimary,
                          ),
                        ),
                        trailing: (current - v).abs() < 0.01
                            ? Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: AppColors.accent,
                              )
                            : null,
                        onTap: () {
                          scope.player.setSpeed(v);
                          scope.settings.setPlaySpeed(v);
                          Navigator.pop(sheetContext);
                        },
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  /// 睡眠定时：自己填分钟数，下次打开还是上次那个数字
  Future<void> _showSleepSheet(AppScope scope) async {
    final controller = TextEditingController(
      text: '${scope.settings.sleepMinutes}',
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Center(child: SheetHandle()),
                  Text('睡眠定时', style: AppText.sectionTitle),
                  const SizedBox(height: 4),
                  Text(
                    scope.player.sleepActive
                        ? '正在计时，还剩 ${_remainingLabel(scope.player.sleepRemaining)}'
                        : '到点后音量慢慢降下来，再暂停播放',
                    style: AppText.caption,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: controller,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(3),
                          ],
                          style: AppText.trackTitle.copyWith(
                            fontSize: 20,
                            color: AppColors.textPrimary,
                          ),
                          cursorColor: AppColors.accent,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: '30',
                            hintStyle: AppText.caption.copyWith(fontSize: 20),
                            helperText: '分钟，填多少都行',
                            helperStyle: AppText.caption.copyWith(fontSize: 11),
                            enabledBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: AppColors.line),
                            ),
                            focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(
                                color: AppColors.accent,
                                width: 1.4,
                              ),
                            ),
                          ),
                          onTapOutside: (_) =>
                              FocusScope.of(sheetContext).unfocus(),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text('分钟', style: AppText.caption),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    onPressed: () {
                      final minutes = int.tryParse(controller.text.trim()) ?? 0;
                      if (minutes <= 0) return;
                      scope.settings.setSleepMinutes(minutes);
                      scope.player.startSleepTimer(Duration(minutes: minutes));
                      Navigator.pop(sheetContext);
                    },
                    child: const Text('开始计时'),
                  ),
                  if (scope.player.sleepActive) ...<Widget>[
                    const SizedBox(height: 6),
                    Center(
                      child: TextButton(
                        onPressed: () {
                          scope.player.cancelSleepTimer();
                          Navigator.pop(sheetContext);
                        },
                        child: Text(
                          '关闭定时',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );

    controller.dispose();
  }

  String _remainingLabel(Duration? d) {
    if (d == null) return '0 分钟';
    final minutes = d.inMinutes;
    final seconds = d.inSeconds.remainder(60);
    if (minutes <= 0) return '$seconds 秒';
    return '$minutes 分 $seconds 秒';
  }

  void _showQueue(AppScope scope) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        final queue = scope.player.queue;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      '播放队列',
                      style: AppText.sectionTitle.copyWith(fontSize: 17),
                    ),
                    const Spacer(),
                    Text('${queue.length} 首', style: AppText.caption),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: queue.length,
                  itemBuilder: (context, index) {
                    final item = queue[index];
                    final isCurrent = item.id == scope.player.current?.id;
                    return ListTile(
                      dense: true,
                      leading: CoverImage(
                        url: item.cover,
                        size: 42,
                        radius: 10,
                      ),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.trackTitle.copyWith(
                          color: isCurrent
                              ? AppColors.accent
                              : AppColors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(item.author, style: AppText.caption),
                      trailing: isCurrent
                          ? EqBars(
                              playing: scope.player.isPlaying,
                              color: AppColors.accent,
                              height: 16,
                              barWidth: 2.4,
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        scope.player.playTrack(item, from: scope.player.queue);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _speedLabel(double v) {
    final s = v.toStringAsFixed(2);
    return '${s.endsWith('0') ? s.substring(0, s.length - 1) : s}x';
  }
}

/// 底行 / 控制行共用的裸图标按钮。按下轻微缩小，给一点触感。
class _SmallControl extends StatefulWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  final double size;

  const _SmallControl({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.size = 24,
  });

  @override
  State<_SmallControl> createState() => _SmallControlState();
}

class _SmallControlState extends State<_SmallControl> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedScale(
        scale: _down ? 0.86 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(
            widget.icon,
            size: widget.size,
            color: widget.active ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 纯色圆播放键：不再用渐变和光晕，只留一块实心色。
class _BigPlay extends StatefulWidget {
  final bool playing;
  final bool loading;
  final VoidCallback onTap;

  const _BigPlay({
    required this.playing,
    required this.loading,
    required this.onTap,
  });

  @override
  State<_BigPlay> createState() => _BigPlayState();
}

class _BigPlayState extends State<_BigPlay> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.94 : 1,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        child: Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.accent,
          ),
          child: widget.loading
              ? const Padding(
                  padding: EdgeInsets.all(22),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : Icon(
                  widget.playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 38,
                ),
        ),
      ),
    );
  }
}

/// 顶栏右侧的倍率按钮
class _SpeedButton extends StatelessWidget {
  final double speed;
  final VoidCallback onTap;

  const _SpeedButton({required this.speed, required this.onTap});

  String get _label {
    final s = speed.toStringAsFixed(2);
    return '${s.endsWith('0') ? s.substring(0, s.length - 1) : s}x';
  }

  @override
  Widget build(BuildContext context) {
    final active = (speed - 1.0).abs() > 0.01;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Text(
          _label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: active ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 全屏手势的主方向。blocked 表示起手在屏幕边缘，让给系统返回。
enum _PanAxis { horizontal, vertical, blocked }

/// 详情面板里的一行「标签 — 值」
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? trailing;
  final VoidCallback? onTap;

  const _InfoRow({
    required this.label,
    required this.value,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: <Widget>[
            SizedBox(width: 62, child: Text(label, style: AppText.caption)),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.trackTitle.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 6),
              Icon(trailing, size: 16, color: AppColors.textSecondary),
            ],
          ],
        ),
      ),
    );
  }
}
