import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/bili_api.dart';
import '../models/audio_quality.dart';
import '../theme.dart';
import '../utils/format.dart';
import 'gradient_button.dart';

/// 音质选择面板。
///
/// 播放页和设置页共用一份：播放页切的是「这一首」，设置页切的是「默认」，
/// 差别只在传进来的 [current] 和副标题文案。
///
/// 面板一打开就先铺出来，每档的实际体积在后台探（一次 playurl 能拿到全部
/// 音轨的带宽），探不到就只显示标称码率——不为了几个数字卡住弹窗。
Future<void> showQualitySheet(
  BuildContext context, {
  required BiliApi api,
  required AudioQuality current,
  required ValueChanged<AudioQuality> onPick,
  String? bvid,
  int cid = 0,
  int seconds = 240,
  String? note,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _QualitySheet(
      api: api,
      current: current,
      onPick: onPick,
      bvid: bvid,
      cid: cid,
      seconds: seconds,
      note: note,
    ),
  );
}

class _QualitySheet extends StatefulWidget {
  const _QualitySheet({
    required this.api,
    required this.current,
    required this.onPick,
    required this.bvid,
    required this.cid,
    required this.seconds,
    required this.note,
  });

  final BiliApi api;
  final AudioQuality current;
  final ValueChanged<AudioQuality> onPick;
  final String? bvid;
  final int cid;
  final int seconds;
  final String? note;

  @override
  State<_QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends State<_QualitySheet> {
  List<AudioStream>? _streams;

  @override
  void initState() {
    super.initState();
    final bvid = widget.bvid;
    if (bvid == null || bvid.isEmpty || widget.cid <= 0) return;
    // 面板已经弹出来了，体积慢慢填，失败就填不上，不影响选
    unawaited(_probe(bvid, widget.cid));
  }

  Future<void> _probe(String bvid, int cid) async {
    try {
      final streams = await widget.api.audioStreams(bvid, cid);
      if (mounted) setState(() => _streams = streams);
    } catch (_) {
      // 探测失败只是少几个体积数字，选项照样能点
    }
  }

  /// 这一档下下来大概多大。探到了就用真实带宽算，没探到返回 null。
  int? _bytesOf(AudioQuality quality) {
    final streams = _streams;
    if (streams == null || streams.isEmpty) return null;
    AudioStream? target;
    if (quality == AudioQuality.auto) {
      target = streams.first;
    } else {
      for (final stream in streams) {
        if (stream.id == quality.audioId) target = stream;
      }
    }
    if (target == null) return null;
    final bytes = target.estimateBytes(widget.seconds);
    return bytes > 0 ? bytes : null;
  }

  /// 服务器没给这一档（老投稿、直播回放常见），标一下省得选了没反应
  bool _missing(AudioQuality quality) {
    final streams = _streams;
    if (streams == null || quality == AudioQuality.auto) return false;
    return !streams.any((s) => s.id == quality.audioId);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Center(child: SheetHandle()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('音质', style: AppText.sectionTitle),
                  const SizedBox(height: 4),
                  Text(
                    widget.note ?? '只对当前这一首生效，想改默认去设置里',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (final quality in AudioQuality.displayOrder)
              _Option(
                quality: quality,
                selected: quality == widget.current,
                bytes: _bytesOf(quality),
                missing: _missing(quality),
                onTap: () {
                  Navigator.pop(context);
                  widget.onPick(quality);
                },
              ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '换档会重新下载这一首，播放不会中断，下完从原来的位置接着放。'
                '无损需要大会员，账号没有会员时会自动改用 192k。',
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary.withValues(alpha: 0.7),
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.quality,
    required this.selected,
    required this.bytes,
    required this.missing,
    required this.onTap,
  });

  final AudioQuality quality;
  final bool selected;
  final int? bytes;
  final bool missing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          quality.label,
                          style: AppText.trackTitle.copyWith(
                            color: selected ? AppColors.accent : null,
                          ),
                        ),
                        if (missing) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            quality.requiresVip ? '需要大会员' : '服务器没给这档',
                            style: AppText.caption.copyWith(
                              fontSize: 11,
                              color: AppColors.textSecondary.withValues(
                                alpha: 0.55,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      quality.detail,
                      style: AppText.caption.copyWith(
                        color: AppColors.textSecondary.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ),
              ),
              if (bytes != null)
                Text(
                  '约 ${formatBytes(bytes!)}',
                  style: AppText.caption.copyWith(
                    fontSize: 12,
                    color: AppColors.textSecondary.withValues(alpha: 0.8),
                  ),
                ),
              const SizedBox(width: 10),
              SizedBox(
                width: 18,
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: AppColors.accent,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
