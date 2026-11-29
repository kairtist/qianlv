import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api/bili_api.dart';
import '../app.dart';
import '../models/bili_extras.dart';
import '../theme.dart';
import '../utils/bili_app.dart';

/// 扫码登录。登录后 Cookie 会注入到所有请求里，
/// 解锁更高音质，也让接口不容易被风控拦。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  QrCodeInfo? _qr;
  Timer? _timer;
  String _hint = '正在获取二维码…';
  bool _loading = true;
  bool _expired = false;
  bool _done = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// 从 B 站切回来的时候，用户可能刚在里面确认完，
  /// 这时候别干等 2 秒的定时器，立刻问一次；二维码要是过期了就直接换新的。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _done) return;
    if (_qr == null || _expired) {
      _load();
      return;
    }
    _poll();
    _startPolling();
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  Future<void> _load() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _expired = false;
      _hint = '正在获取二维码…';
    });
    final scope = AppScope.of(context);
    try {
      final info = await scope.api.qrGenerate();
      if (!mounted) return;
      setState(() {
        _qr = info;
        _loading = false;
        _hint = '用 B 站手机客户端扫码';
      });
      _startPolling();
    } on BiliException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _expired = true;
        _hint = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _expired = true;
        _hint = '网络异常，点下方重试';
      });
    }
  }

  Future<void> _poll() async {
    final info = _qr;
    if (info == null || _done) return;
    final scope = AppScope.of(context);
    try {
      final result = await scope.api.qrPoll(info.key);
      if (!mounted) return;
      if (result.success) {
        _timer?.cancel();
        _done = true;
        final cookie = result.cookie;
        if (cookie == null || cookie.isEmpty) {
          setState(() {
            _expired = true;
            _hint = '登录信息解析失败，请重试';
          });
          return;
        }
        scope.api.cookie = cookie;
        await scope.auth.save(cookie);
        final nav = await scope.api.navInfo();
        if (nav != null) {
          await scope.auth.updateProfile(
            uname: nav['uname']?.toString() ?? '',
            face: nav['face']?.toString() ?? '',
            isVip: nav['vip'] == true,
          );
        }
        if (!mounted) return;
        setState(() => _hint = '登录成功');
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;
        Navigator.of(context).pop(true);
        return;
      }
      if (result.expired) {
        _timer?.cancel();
        setState(() {
          _expired = true;
          _hint = '二维码已过期';
        });
      } else if (result.scanned) {
        setState(() => _hint = '已扫码，请在手机上确认');
      } else if (result.waiting) {
        setState(() => _hint = '等待扫码');
      }
    } catch (_) {
      // 轮询失败不打断，下一轮继续
    }
  }

  /// 把当前这张码存进相册，再把 B 站拽起来。
  ///
  /// 走这条路是因为手机扫自己屏幕太别扭：存好图之后在 B 站里
  /// 「扫一扫 → 相册」点一下就行，顺手还能把图发给朋友帮忙扫。
  Future<void> _saveAndOpen() async {
    final info = _qr;
    if (info == null || _saving || _loading) return;
    setState(() => _saving = true);

    try {
      // 二维码四周必须留白。规范要求至少 4 个模块宽，少了这一圈，
      // 相册里的识别器会直接报「未解析」——用相机对着屏幕扫反而能过，
      // 因为屏幕外还有亮色环境兜着。所以这里单独画一张带安静区的图。
      const double code = 720;
      const double quiet = 90;
      const double side = code + quiet * 2;

      final painter = QrPainter(
        data: info.url,
        version: QrVersions.auto,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        gapless: true,
        // 这两个参数在 4.1 里标了废弃，官方建议改用 eyeStyle / dataModuleStyle，
        // 但那样出来的图是透明底——部分扫码器会把透明当黑底、整张反色，
        // 扫出来就是废码。所以宁可留着这两个。
        // ignore: deprecated_member_use
        color: const Color(0xFF000000),
        // ignore: deprecated_member_use
        emptyColor: const Color(0xFFFFFFFF),
      );

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, side, side),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      canvas.translate(quiet, quiet);
      painter.paint(canvas, const ui.Size(code, code));
      final picture = recorder.endRecording();
      final image = await picture.toImage(side.toInt(), side.toInt());
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('二维码画不出来');

      final name = '千律登录码_${DateTime.now().millisecondsSinceEpoch}.png';
      final err = await saveQrToGallery(data.buffer.asUint8List(), name);
      if (!mounted) return;
      if (err != null) {
        setState(() => _saving = false);
        _say(err);
        return;
      }

      final opened = await openBiliApp();
      if (!mounted) return;
      setState(() => _saving = false);
      if (!opened) {
        _say('图存进相册了，但没找到 B 站客户端，发给朋友扫也行');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _say('保存失败，换台设备扫码也可以');
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
  }

  /// 退出登录，清掉 Cookie
  Future<void> _logout() async {
    final scope = AppScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text('退出登录？', style: AppText.sectionTitle),
        content: Text('只清除登录状态，已缓存的歌不受影响。', style: AppText.caption),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('退出', style: TextStyle(color: Color(0xFFFF6B6B))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await scope.auth.logout();
    scope.api.cookie = null;
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 17),
          color: AppColors.textSecondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('账号', style: AppText.pageTitle),
      ),
      body: ListenableBuilder(
        listenable: scope.auth,
        builder: (context, _) {
          if (scope.auth.isLogin) return _loggedIn(scope);
          return _qrView();
        },
      ),
    );
  }

  Widget _loggedIn(AppScope scope) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
      children: <Widget>[
        Row(
          children: <Widget>[
            ClipOval(
              child: scope.auth.face.isEmpty
                  ? Container(
                      width: 56,
                      height: 56,
                      color: AppColors.surfaceHigh,
                      child: Icon(
                        Icons.person_rounded,
                        color: AppColors.textSecondary,
                      ),
                    )
                  : Image.network(
                      scope.auth.face,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 56,
                        height: 56,
                        color: AppColors.surfaceHigh,
                        child: Icon(
                          Icons.person_rounded,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    scope.auth.uname.isEmpty ? '已登录' : scope.auth.uname,
                    style: AppText.sectionTitle,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    scope.auth.isVip ? '大会员 · 可尝试高音质' : '普通账号 · 192k AAC',
                    style: AppText.caption,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('登录后能做什么', style: AppText.trackTitle),
              const SizedBox(height: 8),
              Text(
                '· 请求带上 Cookie，接口更稳，被风控拦截的概率更低\n'
                '· 可以请求更高码率的音轨（取决于视频本身和账号权益）\n'
                '· Cookie 只存在本机，不上传任何服务器',
                style: AppText.caption.copyWith(height: 1.8),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        TextButton(
          onPressed: _logout,
          child: const Text('退出登录', style: TextStyle(color: Color(0xFFFF6B6B))),
        ),
      ],
    );
  }

  Widget _qrView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
      children: <Widget>[
        Center(
          child: Container(
            width: 240,
            height: 240,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: _loading
                ? Center(
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: AppColors.accent,
                      ),
                    ),
                  )
                : _qr == null
                ? Center(
                    child: Icon(
                      Icons.qr_code_2_rounded,
                      size: 60,
                      color: Colors.black26,
                    ),
                  )
                : Opacity(
                    opacity: _expired ? 0.25 : 1,
                    child: QrImageView(
                      data: _qr!.url,
                      version: QrVersions.auto,
                      backgroundColor: Colors.white,
                      // 二维码自己要一圈安静区，不能贴边。外层容器只有 12px，
                      // 换算下来不到 3 个模块，对着屏幕扫一直在边缘试探。
                      padding: const EdgeInsets.all(8),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Center(
          child: Text(
            _hint,
            style: AppText.caption.copyWith(
              color: _expired
                  ? const Color(0xFFFF6B6B)
                  : AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: FilledButton.icon(
            onPressed: (_qr == null || _loading || _expired || _saving)
                ? null
                : _saveAndOpen,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.surfaceHigh,
              disabledForegroundColor: AppColors.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_rounded, size: 18),
            label: Text(_saving ? '正在存…' : '存二维码并打开 B 站'),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            '存进相册以后，在 B 站里点「扫一扫 → 相册」选这张',
            style: AppText.caption.copyWith(color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ),
        if (_expired) ...<Widget>[
          const SizedBox(height: 12),
          Center(
            child: OutlinedButton(
              onPressed: _load,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppColors.line),
                foregroundColor: AppColors.textPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: const Text('刷新二维码'),
            ),
          ),
        ],
        const SizedBox(height: 30),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('怎么扫', style: AppText.trackTitle),
              const SizedBox(height: 8),
              Text(
                '打开 B 站手机客户端 → 我的 → 右上角扫一扫 → 对准上方二维码，'
                '或者点扫一扫界面右上角的相册、选刚存的那张图 → 手机上点确认。'
                '登录成功后这一页会自己关掉，不用手动切回来。',
                style: AppText.caption.copyWith(height: 1.8),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
