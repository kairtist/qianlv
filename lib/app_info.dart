/// 应用的身份信息。
///
/// 版本号、仓库地址只在这里写一次：关于页、更新检查、免责声明、设置页
/// 都从这里取。以前版本号散在 pubspec 和关于页两处，改一次漏一次。
class AppInfo {
  const AppInfo._();

  static const String name = '千律';

  /// 发版时和 pubspec.yaml 的 version 一起改
  static const String version = '1.5.2';

  /// GitHub 仓库，owner/repo 格式
  static const String repo = 'kairtist/qianlv';

  static const String repoUrl = 'https://github.com/$repo';
  static const String releasesUrl = '$repoUrl/releases/latest';
  static const String issuesUrl = '$repoUrl/issues';

  /// 作者署名
  static const String author = '凯尔希の透明饭盒';
}
