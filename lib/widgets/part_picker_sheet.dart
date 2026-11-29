import 'package:material_ui/material_ui.dart';

import '../api/bili_api.dart';
import '../theme.dart';
import 'cover_image.dart';
import 'gradient_button.dart';

/// 选完分 P 的结果
class PartPickerResult {
  /// 选中的分 P cid
  final Set<int> cids;

  /// 是否加入后自动缓存
  final bool autoCache;

  /// 用户点了「这个跳过」（只有导入收藏夹那种批量场景才有）
  final bool skipped;

  const PartPickerResult({
    required this.cids,
    this.autoCache = false,
    this.skipped = false,
  });

  bool get isEmpty => cids.isEmpty;
}

/// 统一的分 P 选择面板。
///
/// 贴链接、搜索结果、收藏夹导入都走这一个：选中哪几 P 就是哪几首，
/// 每首独立入库，不引入「合集」这一层。
///
/// 返回 null 表示用户放弃（点背景或返回）。
Future<PartPickerResult?> showPartPicker(
  BuildContext context, {
  required VideoDetail detail,
  bool autoCache = false,
  bool allowSkip = false,
}) {
  return showModalBottomSheet<PartPickerResult>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) =>
        _PartPickerSheet(detail: detail, autoCache: autoCache, allowSkip: allowSkip),
  );
}

class _PartPickerSheet extends StatefulWidget {
  final VideoDetail detail;
  final bool autoCache;
  final bool allowSkip;

  const _PartPickerSheet({
    required this.detail,
    required this.autoCache,
    required this.allowSkip,
  });

  @override
  State<_PartPickerSheet> createState() => _PartPickerSheetState();
}

class _PartPickerSheetState extends State<_PartPickerSheet> {
  final Set<int> _selected = <int>{};
  late bool _autoCache;

  List<VideoPart> get _parts => widget.detail.parts;

  @override
  void initState() {
    super.initState();
    _autoCache = widget.autoCache;

    // 链接带 ?p=3 就只勾那一 P；P 不多时默认全勾；太多默认不勾，
    // 免得用户点一下「加入」就把 96 集全下下来。
    final preferred = widget.detail.preferredCid;
    if (preferred != null) {
      _selected.add(preferred);
    } else if (_parts.length <= 20) {
      _selected.addAll(_parts.map((p) => p.cid));
    }
  }

  int get _totalSeconds =>
      _parts.where((p) => _selected.contains(p.cid)).fold(0, (sum, p) => sum + p.duration);

  /// 128kbps 大约每分钟 1MB，只用来给个量级感
  int get _estimatedBytes => _totalSeconds * 16 * 1024;

  bool get _allSelected => _selected.length == _parts.length;

  void _toggle(int cid) {
    setState(() {
      if (!_selected.remove(cid)) _selected.add(cid);
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.74;
    return SizedBox(
      height: height,
      child: Column(
        children: <Widget>[
          const SheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
            child: Row(
              children: <Widget>[
                CoverImage(url: widget.detail.cover, size: 62, radius: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.detail.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.trackTitle.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${widget.detail.author} · ${_parts.length} 个分P',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: AppColors.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
            child: Row(
              children: <Widget>[
                Text(
                  '选择分P',
                  style: AppText.sectionTitle.copyWith(fontSize: 14),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_allSelected) {
                        _selected.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(_parts.map((p) => p.cid));
                      }
                    });
                  },
                  child: Text(
                    _allSelected ? '取消全选' : '全选',
                    style: TextStyle(fontSize: 12.5, color: AppColors.accent),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 8),
              itemCount: _parts.length,
              itemBuilder: (context, index) => _row(_parts[index]),
            ),
          ),
          Container(height: 1, color: AppColors.line),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '加入后自动缓存',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      Switch(
                        value: _autoCache,
                        onChanged: (v) => setState(() => _autoCache = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      if (widget.allowSkip)
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(
                            const PartPickerResult(cids: <int>{}, skipped: true),
                          ),
                          child: Text(
                            '跳过这个',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      Expanded(
                        child: GradientButton(
                          label: _selected.isEmpty
                              ? '选一个分P'
                              : '加入 ${_selected.length} 首'
                                    '${_estimatedBytes > 0 ? ' · 约 ${(_estimatedBytes / 1048576).toStringAsFixed(1)}MB' : ''}',
                          icon: Icons.library_music_rounded,
                          expanded: true,
                          onTap: _selected.isEmpty
                              ? null
                              : () => Navigator.of(context).pop(
                                  PartPickerResult(
                                    cids: Set<int>.of(_selected),
                                    autoCache: _autoCache,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(VideoPart part) {
    final selected = _selected.contains(part.cid);
    final minutes = part.duration ~/ 60;
    final seconds = part.duration % 60;
    return InkWell(
      onTap: () => _toggle(part.cid),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 9, 20, 9),
        child: Row(
          children: <Widget>[
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 21,
              color: selected
                  ? AppColors.accent
                  : AppColors.textSecondary.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 10),
            _partBadge(part.index),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                part.title.isEmpty ? '第 ${part.index} P' : part.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.trackTitle.copyWith(
                  fontSize: 14,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$minutes:${seconds.toString().padLeft(2, '0')}',
              style: AppText.caption.copyWith(fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _partBadge(int index) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'P$index',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: AppColors.accent,
        ),
      ),
    );
  }
}
