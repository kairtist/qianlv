import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// 统一的封面渲染：圆角 + 占位渐变 + Referer 头（B 站图床需要）。
class CoverImage extends StatelessWidget {
  final String url;

  /// 高度。宽度由 [ratio] 换算，因此列表行高不会因比例变化而抖动。
  final double size;

  /// 宽 / 高。B 站封面原图是 16:9，这里默认 4:3 折中：
  /// 1:1 会裁掉左右各 22%，4:3 只裁 12.5%。
  final double ratio;

  final double radius;

  const CoverImage({
    super.key,
    required this.url,
    this.size = 56,
    this.ratio = 4 / 3,
    this.radius = 14,
  });

  double get _width => size * ratio;

  @override
  Widget build(BuildContext context) {
    final child = url.isEmpty
        ? _placeholder()
        : CachedNetworkImage(
            imageUrl: url,
            width: _width,
            height: size,
            fit: BoxFit.cover,
            fadeInDuration: const Duration(milliseconds: 220),
            httpHeaders: const <String, String>{
              'Referer': 'https://www.bilibili.com/',
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
            },
            placeholder: (context, url) => _placeholder(),
            errorWidget: (context, url, error) => _placeholder(),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(width: _width, height: size, child: child),
    );
  }

  Widget _placeholder() {
    return Container(
      width: _width,
      height: size,
      decoration: BoxDecoration(gradient: kAccentGradient),
      child: Icon(
        Icons.graphic_eq_rounded,
        color: Colors.white.withValues(alpha: 0.85),
        size: size * 0.4,
      ),
    );
  }
}
