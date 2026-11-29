import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// 登录态。只存 Cookie 串和展示用的昵称头像，不存密码。
class AuthStore extends ChangeNotifier {
  static const String _boxName = 'auth';

  late final Box<dynamic> _box;

  Future<void> init() async {
    _box = await Hive.openBox<dynamic>(_boxName);
  }

  String? get cookie => _box.get('cookie') as String?;

  bool get isLogin => (cookie ?? '').isNotEmpty;

  String get uname => _box.get('uname') as String? ?? '';

  String get face => _box.get('face') as String? ?? '';

  bool get isVip => _box.get('isVip') as bool? ?? false;

  Future<void> save(
    String cookie, {
    String uname = '',
    String face = '',
    bool isVip = false,
  }) async {
    await _box.putAll(<String, dynamic>{
      'cookie': cookie,
      'uname': uname,
      'face': face,
      'isVip': isVip,
    });
    notifyListeners();
  }

  Future<void> updateProfile({
    required String uname,
    required String face,
    required bool isVip,
  }) async {
    await _box.putAll(<String, dynamic>{
      'uname': uname,
      'face': face,
      'isVip': isVip,
    });
    notifyListeners();
  }

  Future<void> logout() async {
    await _box.clear();
    notifyListeners();
  }
}
