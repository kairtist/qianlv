import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../models/track.dart';
import '../theme.dart';

/// 封面从底部小卡片飞进播放页时用的 hero tag。
///
/// 必须带上 id：播放页里三页（上一首 / 当前 / 下一首）同时存在，
/// 用固定 tag 会「同帧多个相同 tag」直接抛异常。
String coverHeroTag(Track track) => 'cover-hero-${track.id}';

/// 把一张封面包成可以「飞」的 Hero。
///
/// 默认的 Hero 只插值矩形，圆角是瞬变的 —— 从 16 跳到 28 会看到
/// 边角「啪」地一换。所以飞行过程交给自己画：[flightShuttleBuilder]
/// 里按动画进度把圆角一起插，看起来才是同一张卡片长大了。
class CoverHero extends StatelessWidget {
  final Track track;
  final Widget child;

  /// 起飞端和落地端的圆角
  final double fromRadius;
  final double toRadius;

  const CoverHero({
    super.key,
    required this.track,
    required this.child,
    this.fromRadius = 16,
    this.toRadius = 28,
  });

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: coverHeroTag(track),
      flightShuttleBuilder:
          (
            BuildContext flightContext,
            Animation<double> animation,
            HeroFlightDirection direction,
            BuildContext fromContext,
            BuildContext toContext,
          ) {
            return AnimatedBuilder(
              animation: animation,
              builder: (BuildContext context, Widget? _) {
                final double t = Curves.easeOutCubic.transform(
                  animation.value.clamp(0.0, 1.0),
                );
                return ClipRRect(
                  borderRadius: BorderRadius.circular(
                    fromRadius + (toRadius - fromRadius) * t,
                  ),
                  child: _FlyingCover(url: track.cover),
                );
              },
            );
          },
      // 起飞后原地留一个同尺寸的空位，别让卡片塌掉。
      // 不留封面本体：不然会同时看到「飞的那张」和「还在原地的这张」
      placeholderBuilder: (BuildContext context, Size size, Widget child) =>
          SizedBox(width: size.width, height: size.height),
      child: child,
    );
  }
}

/// 飞行途中用的封面：铺满、无固定尺寸，圆形裁切交给外面的 ClipRRect。
class _FlyingCover extends StatelessWidget {
  const _FlyingCover({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return const DecoratedBox(
        decoration: BoxDecoration(gradient: kAccentGradient),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      httpHeaders: const <String, String>{
        'Referer': 'https://www.bilibili.com/',
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      },
      errorWidget: (context, url, error) => const DecoratedBox(
        decoration: BoxDecoration(gradient: kAccentGradient),
      ),
    );
  }
}
