import 'package:material_ui/material_ui.dart';

import 'data/app_settings.dart';

/// 应用调色板。
///
/// 这些颜色会在「深色 / 浅色」之间切换，所以不能是 `const`——
/// 切换时整体改值，再由最外层重建整棵树，和主题色的机制一致。
class AppColors {
  static bool isLight = false;

  static Color bg = const Color(0xFF08080B);
  static Color surface = const Color(0xFF14141A);
  static Color surfaceHigh = const Color(0xFF1E1E27);
  static Color line = const Color(0xFF2A2A35);
  static Color textPrimary = const Color(0xFFF3F3F6);
  static Color textSecondary = const Color(0xFF8E8E9C);

  /// 浮在封面上时的文字/图标色，两种模式下都用白色（封面永远是深背景）
  static const Color onCover = Color(0xFFF7F7FA);

  /// 强调色。可在设置里切换，所以不是 const。
  static Color accent = const Color(0xFFFB7299);
  static Color accentAlt = const Color(0xFF8B7BFF);

  static void applyAccent(AccentOption option) {
    accent = option.color;
    accentAlt = option.alt;
  }

  static void applyBrightness(Brightness brightness, {bool oled = false}) {
    isLight = brightness == Brightness.light;
    if (isLight) {
      bg = const Color(0xFFF6F6F9);
      surface = const Color(0xFFFFFFFF);
      surfaceHigh = const Color(0xFFEDEDF3);
      line = const Color(0xFFE1E1EA);
      textPrimary = const Color(0xFF16161C);
      textSecondary = const Color(0xFF6F6F7C);
    } else if (oled) {
      // OLED 屏：背景压到纯黑，像素直接熄灭；卡片用极暗灰区分层次
      bg = const Color(0xFF000000);
      surface = const Color(0xFF0C0C0F);
      surfaceHigh = const Color(0xFF17171C);
      line = const Color(0xFF232329);
      textPrimary = const Color(0xFFF3F3F6);
      textSecondary = const Color(0xFF8B8B98);
    } else {
      bg = const Color(0xFF08080B);
      surface = const Color(0xFF14141A);
      surfaceHigh = const Color(0xFF1E1E27);
      line = const Color(0xFF2A2A35);
      textPrimary = const Color(0xFFF3F3F6);
      textSecondary = const Color(0xFF8E8E9C);
    }
  }
}

/// 强调色渐变。跟着 [AppColors.accent] 变，因此是 getter 而不是常量。
LinearGradient get kAccentGradient => LinearGradient(
  colors: <Color>[AppColors.accent, AppColors.accentAlt],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

/// 播放页底部的压暗渐变：深色模式压到黑，浅色模式压到白
LinearGradient get kPlayerBackdrop => LinearGradient(
  colors: <Color>[
    AppColors.bg.withValues(alpha: AppColors.isLight ? 0.85 : 0.90),
    AppColors.bg.withValues(alpha: AppColors.isLight ? 0.95 : 0.95),
    AppColors.bg,
  ],
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: const <double>[0.0, 0.55, 1.0],
);

/// 模糊背景版本：上半部留透，让封面的颜色透出来，
/// 只在歌名和底部按钮那一段压暗，保证字还看得清。
LinearGradient get kPlayerBackdropBlurred => LinearGradient(
  colors: <Color>[
    AppColors.bg.withValues(alpha: AppColors.isLight ? 0.20 : 0.34),
    AppColors.bg.withValues(alpha: AppColors.isLight ? 0.42 : 0.58),
    AppColors.bg.withValues(alpha: AppColors.isLight ? 0.78 : 0.88),
    AppColors.bg.withValues(alpha: AppColors.isLight ? 0.90 : 0.96),
  ],
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  stops: const <double>[0.0, 0.42, 0.74, 1.0],
);

ThemeData buildAppTheme(
  AccentOption option,
  Brightness brightness, {
  bool oled = false,
}) {
  AppColors.applyBrightness(brightness, oled: oled);
  AppColors.applyAccent(option);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.accent,
        brightness: brightness,
      ).copyWith(
        surface: AppColors.bg,
        primary: AppColors.accent,
        secondary: AppColors.accentAlt,
      );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
  );

  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
    ),
    dialogTheme: DialogThemeData(backgroundColor: AppColors.surfaceHigh),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surfaceHigh,
      contentTextStyle: TextStyle(color: AppColors.textPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 3,
      activeTrackColor: AppColors.accent,
      inactiveTrackColor: AppColors.line,
      thumbColor: AppColors.isLight ? AppColors.accent : Colors.white,
      overlayColor: AppColors.accent.withValues(alpha: 0.16),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      trackShape: const RoundedRectSliderTrackShape(),
    ),
    textTheme: base.textTheme.apply(
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    ),
  );
}

/// 常用文本样式，集中管理避免页面里散落魔法数字。
///
/// 因为颜色会随主题变，所以是 getter（不能是 ）。
class AppText {
  static TextStyle get pageTitle => TextStyle(
    fontSize: 30,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: AppColors.textPrimary,
  );

  static TextStyle get sectionTitle => TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get trackTitle => TextStyle(
    fontSize: 15,
    height: 1.3,
    fontWeight: FontWeight.w500,
    color: AppColors.textPrimary,
  );

  static TextStyle get caption =>
      TextStyle(fontSize: 12, height: 1.3, color: AppColors.textSecondary);

  static TextStyle get playerTitle => TextStyle(
    fontSize: 23,
    height: 1.3,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: AppColors.textPrimary,
  );

  static TextStyle get playerArtist =>
      TextStyle(fontSize: 14, color: AppColors.textSecondary);
}
