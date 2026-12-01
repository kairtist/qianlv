import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../models/track.dart';
import '../theme.dart';
import 'gradient_button.dart';

/// 这一次运行里已经试过、但没拿到简介的曲目。
///
/// 只放内存，不写盘：下次打开 app 还会再试一次（网络可能已经好了），
/// 但同一次使用里不会因为来回切歌反复打接口。
final Set<String> _tried = <String>{};

/// 取简介：本地有就直接给，没有就回源拿一次并写回音频库。
///
/// 拿不到返回 null，不抛异常——简介缺失不是错误，界面据此说「没有」就行。
/// [force] 给手动点开用：预取失败过的歌，用户主动想看时应该再试一次，
/// 不能因为「这次运行试过了」就永远说没有。
Future<String?> loadDesc(
  AppScope scope,
  Track track, {
  bool force = false,
}) async {
  final local = track.desc.trim();
  if (local.isNotEmpty) return track.desc;

  if (!force && _tried.contains(track.id)) return null;
  _tried.add(track.id);

  try {
    final detail = await scope.api.resolve(track.bvid);
    var partDesc = '';
    for (final p in detail.parts) {
      if (p.cid == track.cid) {
        partDesc = p.desc.trim();
        break;
      }
    }
    final text = partDesc.isNotEmpty ? partDesc : detail.desc;
    if (text.trim().isEmpty) return null;

    // 写回音频库，下次打开就不用再请求。拿不到这条（比如已经移出库）就只返回
    final fresh = scope.library.byId(track.id);
    if (fresh != null) {
      fresh.desc = text;
      await scope.library.put(fresh);
    }
    return text;
  } catch (_) {
    return null;
  }
}

/// 播放时顺手预取，不 await、不打扰界面。
void prefetchDesc(AppScope scope, Track? track) {
  if (track == null) return;
  if (track.desc.trim().isNotEmpty) return;
  if (_tried.contains(track.id)) return;
  unawaited(loadDesc(scope, track));
}

/// 简介页：从底部滑上来，接近全屏，正文可滚可选中。
///
/// 这里只放简介原文，不放任何操作项——换音质、重命名、BV 号那些在
/// 音频库的三点菜单里。
Future<void> showDescSheet(
  BuildContext context,
  AppScope scope,
  Track track,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _DescSheet(scope: scope, track: track),
  );
}

class _DescSheet extends StatefulWidget {
  const _DescSheet({required this.scope, required this.track});

  final AppScope scope;
  final Track track;

  @override
  State<_DescSheet> createState() => _DescSheetState();
}

class _DescSheetState extends State<_DescSheet> {
  String? _text;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final local = widget.track.desc.trim();
    if (local.isNotEmpty) {
      _text = widget.track.desc;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final text = await loadDesc(widget.scope, widget.track, force: true);
    if (!mounted) return;
    setState(() {
      _text = text;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.92;

    return SizedBox(
      height: height,
      child: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            const SizedBox(height: 10),
            const SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 12, 10),
              child: Row(
                children: <Widget>[
                  Text('简介', style: AppText.sectionTitle),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.track.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption,
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: AppColors.line),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: 12),
            Text('正在读取简介…', style: AppText.caption),
          ],
        ),
      );
    }

    final text = _text?.trim() ?? '';
    if (text.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            '这首没有简介，或者没拿到。\n有些 UP 主把歌词放在评论区，这里也看不到。',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(height: 1.7),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
      child: SelectableText(
        text,
        style: TextStyle(
          fontSize: 14.5,
          height: 1.85,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}
