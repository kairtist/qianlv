import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/bili_api.dart';
import '../app.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/cover_image.dart';
import '../widgets/gradient_button.dart';

Future<void> openAddPage(BuildContext context, {String? initialText}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => AddPage(initialText: initialText),
  );
}

class AddPage extends StatefulWidget {
  /// 从搜索页带过来的链接 / BV 号，非空时进入即自动解析
  final String? initialText;

  const AddPage({super.key, this.initialText});

  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  final TextEditingController _controller = TextEditingController();
  final Set<int> _selectedCids = <int>{};

  bool _resolving = false;
  bool _adding = false;
  bool _autoCache = true;
  bool _autoCacheInited = false;
  String? _error;
  VideoDetail? _detail;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 首次进入时跟随设置里的「加入即缓存」
    if (!_autoCacheInited) {
      _autoCacheInited = true;
      _autoCache = AppScope.of(context).settings.autoCache;

      final preset = widget.initialText?.trim();
      if (preset != null && preset.isNotEmpty) {
        _controller.text = preset;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _resolve();
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final height = MediaQuery.sizeOf(context).height * 0.9;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: <Widget>[
            const SizedBox(height: 10),
            const SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 6),
              child: Row(
                children: <Widget>[
                  Text(
                    '添加音频',
                    style: AppText.sectionTitle.copyWith(fontSize: 19),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
                children: <Widget>[
                  _inputCard(),
                  const SizedBox(height: 16),
                  GradientButton(
                    label: '解析链接',
                    icon: Icons.auto_awesome_rounded,
                    loading: _resolving,
                    expanded: true,
                    onTap: _resolve,
                  ),
                  if (_error != null) _errorBox(_error!),
                  if (_detail != null) ..._preview(_detail!),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Column(
        children: <Widget>[
          TextField(
            controller: _controller,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontSize: 14, height: 1.5),
            decoration: InputDecoration(
              hintText: '粘贴视频链接、BV 号或 b23.tv 短链\n例如 BV1xx411c7mu',
              hintStyle: AppText.caption.copyWith(height: 1.6),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.all(14),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 6, bottom: 4),
            child: Row(
              children: <Widget>[
                TextButton.icon(
                  onPressed: _paste,
                  icon: const Icon(Icons.content_paste_rounded, size: 16),
                  label: const Text('从剪贴板粘贴', style: TextStyle(fontSize: 12.5)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    _controller.clear();
                    setState(() {
                      _detail = null;
                      _error = null;
                    });
                  },
                  child: Text(
                    '清空',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBox(String message) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFFF5252).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            size: 17,
            color: Color(0xFFFF8A80),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: AppText.caption.copyWith(
                color: const Color(0xFFFF8A80),
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _preview(VideoDetail detail) {
    return <Widget>[
      const SizedBox(height: 22),
      Row(
        children: <Widget>[
          CoverImage(url: detail.cover, size: 74, radius: 16),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  detail.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.trackTitle.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 6),
                Text(
                  '${detail.author} · ${detail.parts.length} 个分P',
                  style: AppText.caption,
                ),
              ],
            ),
          ),
        ],
      ),
      if (detail.parts.length > 1) ...<Widget>[
        const SizedBox(height: 20),
        Row(
          children: <Widget>[
            Text('选择分P', style: AppText.sectionTitle.copyWith(fontSize: 14)),
            const Spacer(),
            TextButton(
              onPressed: () {
                setState(() {
                  if (_selectedCids.length == detail.parts.length) {
                    _selectedCids.clear();
                  } else {
                    _selectedCids
                      ..clear()
                      ..addAll(detail.parts.map((p) => p.cid));
                  }
                });
              },
              child: Text(
                _selectedCids.length == detail.parts.length ? '取消全选' : '全选',
                style: TextStyle(fontSize: 12.5, color: AppColors.accent),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ...detail.parts.map(_partRow),
      ],
      const SizedBox(height: 20),
      Row(
        children: <Widget>[
          Switch(
            value: _autoCache,
            onChanged: (value) => setState(() => _autoCache = value),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '加入后自动缓存到本地',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      GradientButton(
        label: '加入音频库（${_selectedCids.length}）',
        icon: Icons.library_music_rounded,
        loading: _adding,
        expanded: true,
        onTap: _add,
      ),
    ];
  }

  Widget _partRow(VideoPart part) {
    final selected = _selectedCids.contains(part.cid);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() {
            if (!selected) {
              _selectedCids.add(part.cid);
            } else {
              _selectedCids.remove(part.cid);
            }
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.10)
                : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? AppColors.accent.withValues(alpha: 0.35)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: selected ? AppColors.accent : AppColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'P${part.index}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  part.title.isEmpty ? '第 ${part.index} P' : part.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatPosition(Duration(seconds: part.duration)),
                style: AppText.caption.copyWith(fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _controller.text = text;
    if (mounted) setState(() {});
  }

  Future<void> _resolve() async {
    FocusScope.of(context).unfocus();
    final scope = AppScope.of(context);
    setState(() {
      _resolving = true;
      _error = null;
      _detail = null;
    });

    try {
      final detail = await scope.api.resolve(_controller.text);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        // 链接带 ?p= 就只选那一 P；分 P 不多时默认全选；太多时先不选，
        // 让用户自己拿主意，避免手一滑把几百集全下进去。
        final preferred = detail.preferredCid;
        if (preferred != null) {
          _selectedCids..clear()..add(preferred);
        } else if (detail.parts.length <= 20) {
          _selectedCids..clear()..addAll(detail.parts.map((p) => p.cid));
        } else {
          _selectedCids.clear();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  Future<void> _add() async {
    final detail = _detail;
    if (detail == null || _selectedCids.isEmpty) return;

    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    final tracks = detail
        .toTracks()
        .where((t) => _selectedCids.contains(t.cid))
        .toList();
    if (tracks.isEmpty) return;

    setState(() => _adding = true);
    await scope.library.putAll(tracks);

    if (_autoCache) {
      for (final track in tracks) {
        await scope.downloads.enqueue(track);
      }
    }

    if (!mounted) return;
    setState(() => _adding = false);
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          _autoCache
              ? '已加入 ${tracks.length} 首，正在后台缓存'
              : '已加入 ${tracks.length} 首',
        ),
      ),
    );
  }
}
