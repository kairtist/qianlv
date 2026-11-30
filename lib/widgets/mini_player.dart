import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../pages/player_page.dart';
import '../theme.dart';
import '../widgets/cover_hero.dart';
import '../widgets/cover_image.dart';

/// 底部常驻的「继续收听」卡片。
///
/// 背景用当前曲目的封面虚化，比纯渐变更有专辑感；
/// 模糊是一次性的图层，滚动时不会每帧重算。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      // 缓存进度存在 downloads 里，所以要一起听
      listenable: Listenable.merge(<Listenable>[
        scope.player,
        scope.downloads,
      ]),
      builder: (context, _) {
        final track = scope.player.current;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.35),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: track == null
              ? const SizedBox.shrink(key: ValueKey<String>('empty'))
              : Padding(
                  key: const ValueKey<String>('mini'),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    10 + MediaQuery.paddingOf(context).bottom * 0.2,
                  ),
                  child: GestureDetector(
                    onTap: () => openPlayerPage(context),
                    child: SizedBox(
                      height: 86,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            _blurredCover(track.cover),
                            // 压暗，保证白字在浅色封面上也看得清
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: <Color>[
                                    Color(0x73000000),
                                    Color(0xB8000000),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.10),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: _ProgressLine(scope: scope),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                              ),
                              child: Row(
                                children: <Widget>[
                                  // 58×58 的这一张会一路飞到播放页中间，
                                  // 变成那张 300 多宽的大封面
                                  CoverHero(
                                    track: track,
                                    child: CoverImage(
                                      url: track.cover,
                                      size: 58,
                                      radius: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          '继续收听',
                                          style: AppText.caption.copyWith(
                                            fontSize: 10,
                                            letterSpacing: 1.6,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white.withValues(
                                              alpha: 0.72,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          track.displayTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppText.trackTitle.copyWith(
                                            fontSize: 14,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          scope.player.loading
                                              ? '正在缓存 ${(scope.player.cacheProgress * 100).round()}%'
                                              : track.author,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppText.caption.copyWith(
                                            fontSize: 11,
                                            color: Colors.white.withValues(
                                              alpha: 0.62,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  _PlayCircle(
                                    playing: scope.player.isPlaying,
                                    loading: scope.player.loading,
                                    onTap: scope.player.toggle,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _blurredCover(String url) {
    if (url.isEmpty) {
      return DecoratedBox(decoration: BoxDecoration(gradient: kAccentGradient));
    }
    return RepaintBoundary(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          httpHeaders: <String, String>{'Referer': 'https://www.bilibili.com/'},
          fadeInDuration: const Duration(milliseconds: 200),
          placeholder: (context, url) =>
              ColoredBox(color: AppColors.surfaceHigh),
          errorWidget: (context, url, error) => DecoratedBox(
            decoration: BoxDecoration(gradient: kAccentGradient),
          ),
        ),
      ),
    );
  }
}

class _PlayCircle extends StatelessWidget {
  final bool playing;
  final bool loading;
  final VoidCallback onTap;

  const _PlayCircle({
    required this.playing,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: loading
            ? const Padding(
                padding: EdgeInsets.all(13),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                ),
              )
            : Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.black,
                size: 27,
              ),
      ),
    );
  }
}

class _ProgressLine extends StatelessWidget {
  final AppScope scope;

  const _ProgressLine({required this.scope});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: scope.player.positionStream,
      builder: (context, snapshot) {
        final total = scope.player.duration?.inMilliseconds ?? 0;
        final position = snapshot.data?.inMilliseconds ?? 0;
        final ratio = total <= 0 ? 0.0 : (position / total).clamp(0.0, 1.0);

        return Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: ratio == 0 ? 0.0001 : ratio,
            child: Container(
              height: 2,
              decoration: BoxDecoration(
                gradient: kAccentGradient,
                borderRadius: BorderRadius.only(topRight: Radius.circular(2)),
              ),
            ),
          ),
        );
      },
    );
  }
}
