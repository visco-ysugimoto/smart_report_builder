import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 新 UI 全体で使う色と型。ライトは白ベース + 青アクセントの Material 3。
class AppTheme {
  static const Color seed = Color(0xFF2F6BFF);
  static const Color surfaceTint = Color(0xFFF5F8FF);
  static const double captionSize = 12;
  static const double badgeSize = 11;

  /// スライド面。操作画面のテーマに関係なく、出力と同じ白を保つ。
  static const Color slideSurface = Colors.white;

  /// 白いスライド面上の文字。ライト時の本文色と同じ濃さにする。
  static const Color slideInk = Color(0xFF1F2A44);

  static ThemeData light() => _build(
        brightness: Brightness.light,
        surface: Colors.white,
        scaffold: surfaceTint,
        body: const Color(0xFF1F2A44),
      );

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        surface: null,
        scaffold: null,
        body: null,
      );

  static ThemeData _build({
    required Brightness brightness,
    required Color? surface,
    required Color? scaffold,
    required Color? body,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      surface: surface,
    );
    final card = surface ?? scheme.surfaceContainerLow;
    final field = surface ?? scheme.surfaceContainerHighest;
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: scaffold ?? scheme.surface,
      visualDensity: VisualDensity.standard,
      fontFamily: defaultTargetPlatform == TargetPlatform.windows
          ? 'Yu Gothic UI'
          : null,
      fontFamilyFallback: defaultTargetPlatform == TargetPlatform.windows
          ? const ['Meiryo UI', 'Segoe UI']
          : null,
    );
    return base.copyWith(
      textTheme: body == null
          ? base.textTheme
          : base.textTheme.apply(
              bodyColor: body,
              displayColor: body,
            ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: card,
        selectedColor: scheme.primaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
    );
  }
}

/// 画面内で使う固定寸法。
class AppDims {
  static const double sidebarWidth = 300;
  static const double guideWidth = 248;
  static const double guideCollapsedWidth = 44;
  static const double rightPaneWidth = 360;
  static const double timelineWidth = 220;
  static const double stepHeaderHeight = 72;
  static const double gutter = 16;
  static const double presetBarHeight = 48;
  static const double noticeSlotHeight = 36;
}
