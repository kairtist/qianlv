import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api/bili_api.dart';
import '../app.dart';
import '../models/bili_extras.dart';
import '../theme.dart';

/// 扫码登录。登录后 Cookie 会注入到所有请求里，
/// 解锁更高音质，也让接口不容易被风控拦。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  QrCodeInfo? _qr;
  Timer? _timer;
  String _hint = '正在获取二维码…';
  bool _loading = true;
  bool _expired = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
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
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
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
                      padding: EdgeInsets.zero,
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
                '打开 B 站手机客户端 → 我的 → 右上角扫一扫 → 扫描上方二维码 → '
                '在手机上点确认。登录成功后这一页会自动关闭。',
                style: AppText.caption.copyWith(height: 1.8),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
