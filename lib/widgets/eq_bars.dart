import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 四根会跳的小音柱，代替原来那个静态的「均衡器」图标。
///
/// 为什么不用 `Icons.graphic_eq`：那是个图标，永远一个样子，正在播和暂停
/// 长得一模一样。声音是动的，标识也该动。
///
/// 性能上只开销 4 个 `Container`：`_c` 是一个共享的 ticker，
/// 四根柱子的高度各自按不同的频率和相位算，所以看起来是「各跳各的」
/// 而不是整排一起呼吸。整块外面套 RepaintBoundary，不牵动列表。
class EqBars extends StatefulWidget {
  /// 没在播放时柱子会落到静止形态，并且把 ticker 停掉，不空转
  final bool playing;

  /// 整体高度。每一根最高就是它
  final double height;

  final Color color;

  /// 柱宽，间距按柱宽的 1.1 倍自动算
  final double barWidth;

  const EqBars({
    super.key,
    required this.playing,
    this.height = 18,
    this.barWidth = 2.5,
    this.color = Colors.white,
  });

  @override
  State<EqBars> createState() => _EqBarsState();
}

class _EqBarsState extends State<EqBars>
    with SingleTickerProviderStateMixin {
  static const int _count = 4;

  /// 每根的频率倍率和相位。数字是随手调的，只要互不成整数比就不齐步走
  static const List<double> _speed = <double>[1.00, 1.43, 0.79, 1.67];
  static const List<double> _phase = <double>[0.00, 0.31, 0.62, 0.14];

  /// 暂停时的高度比例，做成高低错落，看起来像「停在那一拍」
  static const List<double> _rest = <double>[0.30, 0.55, 0.38, 0.30];

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(EqBars old) {
    super.didUpdateWidget(old);
    if (widget.playing == old.playing) return;
    if (widget.playing) {
      _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _level(int i, double t) {
    // 0~1 的正弦，叠一点点二次谐波，免得像纯粹的摆锤
    final double a =
        0.5 + 0.5 * math.sin((t * _speed[i] + _phase[i]) * 2 * math.pi);
    final double b = 0.5 + 0.5 * math.sin((t * _speed[i] * 2 + _phase[i]) * 2 * math.pi);
    return (a * 0.78 + b * 0.22).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final double gap = widget.barWidth * 1.1;
    final double width = widget.barWidth * _count + gap * (_count - 1);

    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: widget.height,
        child: widget.playing
            ? AnimatedBuilder(
                animation: _c,
                builder: (BuildContext context, Widget? _) {
                  return _row(gap, (int i) {
                    // 0.26 是地板：柱子从不完全消失，只是沉下去
                    final double v = 0.26 + _level(i, _c.value) * 0.74;
                    return widget.height * v;
                  });
                },
              )
            : _row(gap, (int i) => widget.height * _rest[i]),
      ),
    );
  }

  Widget _row(double gap, double Function(int) heightOf) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List<Widget>.generate(_count, (int i) {
        return AnimatedContainer(
          // 播放时高度每帧都在变，duration 归零，等于直接赋值；
          // 暂停那一下用 220ms 收回静止形态，不会「啪」地跳
          duration: widget.playing
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: widget.barWidth,
          height: heightOf(i),
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: BorderRadius.circular(widget.barWidth / 2),
          ),
        );
      }),
    );
  }
}
