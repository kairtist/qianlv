/// 应用的身份信息。
///
/// 版本号、仓库地址只在这里写一次：关于页、更新检查、免责声明、设置页
/// 都从这里取。以前版本号散在 pubspec 和关于页两处，改一次漏一次。
class AppInfo {
  const AppInfo._();

  static const String name = '千律';

  /// 发版时和 pubspec.yaml 的 version 一起改
  static const String version = '1.6.2';

  /// 引导页的「第几版」。
  ///
  /// 只在**引导内容真的变了**的时候加一，纯修 bug 的版本别动它——
  /// 不然老用户每升一次就要被塞三屏。加一之后，所有没看过这一版的人
  /// （包括同意过条款的老用户）下次启动都会看一遍。
  static const int onboardingVersion = 3;

  /// GitHub 仓库，owner/repo 格式
  static const String repo = 'kairtist/qianlv';

  static const String repoUrl = 'https://github.com/$repo';
  static const String releasesUrl = '$repoUrl/releases/latest';
  static const String issuesUrl = '$repoUrl/issues';

  /// 作者署名
  static const String author = '凯尔希の透明饭盒';
}
