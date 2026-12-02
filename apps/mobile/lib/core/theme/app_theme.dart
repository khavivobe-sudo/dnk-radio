import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'arch_page_transitions.dart';
import 'day_phase.dart';

/// Global Material 3 theme for DNK Radio.
///
/// The theme is lit by a [DayPalette] — the house subtly changes its ink, plum,
/// silver and violet with the real clock. `AppTheme.dark()` still returns the
/// default midnight look, so isolated previews and tests are deterministic.
abstract final class AppTheme {
  static ThemeData dark({DayPalette palette = DayPalette.midnight}) {
    final scheme = ColorScheme.dark(
      primary: palette.accent,
      onPrimary: DnkColors.textOnGold,
      primaryContainer: DnkColors.goldDeep,
      onPrimaryContainer: DnkColors.goldGlow,
      secondary: palette.moon,
      onSecondary: palette.ink,
      secondaryContainer: palette.surface3,
      onSecondaryContainer: DnkColors.textPrimary,
      tertiary: DnkColors.lotus,
      onTertiary: palette.ink,
      error: DnkColors.danger,
      onError: Colors.white,
      surface: palette.surface,
      onSurface: DnkColors.textPrimary,
      surfaceContainerHighest: palette.surface3,
      onSurfaceVariant: DnkColors.textSecondary,
      outline: palette.border,
      outlineVariant: palette.borderSoft,
      shadow: Colors.black,
      inverseSurface: DnkColors.textPrimary,
      onInverseSurface: palette.ink,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.ink,
      canvasColor: palette.ink,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[palette],
      textTheme: _textTheme(base.textTheme),
      primaryTextTheme: _textTheme(base.primaryTextTheme),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: DnkColors.textPrimary, size: 22),
        titleTextStyle: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: DnkColors.textPrimary,
          letterSpacing: 0.1,
        ),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.surface2,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          side: BorderSide(color: palette.borderSoft),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.borderSoft,
        thickness: 1,
        space: 1,
      ),
      iconTheme: const IconThemeData(color: DnkColors.textSecondary, size: 22),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.surface2,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: const TextStyle(color: DnkColors.textTertiary, fontSize: 14.5),
        labelStyle: const TextStyle(color: DnkColors.textSecondary, fontSize: 14.5),
        floatingLabelStyle: TextStyle(color: palette.accent, fontSize: 14),
        prefixIconColor: DnkColors.textTertiary,
        suffixIconColor: DnkColors.textTertiary,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          borderSide: BorderSide(color: palette.borderSoft),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          borderSide: BorderSide(color: palette.borderSoft),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          borderSide: BorderSide(color: palette.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          borderSide: const BorderSide(color: DnkColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          borderSide: const BorderSide(color: DnkColors.danger, width: 1.4),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: palette.accent,
          foregroundColor: DnkColors.textOnGold,
          disabledBackgroundColor: palette.surface3,
          disabledForegroundColor: DnkColors.textTertiary,
          elevation: 0,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          textStyle: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DnkRadius.md)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: DnkColors.gold,
          textStyle: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DnkColors.gold,
          side: BorderSide(color: palette.border),
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DnkRadius.md)),
          textStyle: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.surface2,
        selectedColor: DnkColors.goldDeep,
        disabledColor: palette.surface3,
        side: BorderSide(color: palette.borderSoft),
        labelStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: DnkColors.textSecondary,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 13,
          color: DnkColors.textPrimary,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DnkRadius.pill)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: palette.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        ),
        showDragHandle: true,
        dragHandleColor: palette.border,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface2,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DnkRadius.lg)),
        titleTextStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: DnkColors.textPrimary,
        ),
        contentTextStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14.5,
          height: 1.5,
          color: DnkColors.textSecondary,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.surface3,
        contentTextStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14,
          color: DnkColors.textPrimary,
        ),
        actionTextColor: DnkColors.gold,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          side: BorderSide(color: palette.border),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: DnkColors.gold,
        unselectedLabelColor: DnkColors.textTertiary,
        indicatorColor: DnkColors.gold,
        dividerColor: Colors.transparent,
        labelStyle: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.accent,
        linearTrackColor: palette.surface3,
        circularTrackColor: palette.surface3,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: palette.accent,
        inactiveTrackColor: palette.surface3,
        thumbColor: DnkColors.goldBright,
        overlayColor: DnkColors.gold.withValues(alpha: 0.13),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? DnkColors.goldBright : DnkColors.textTertiary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? DnkColors.goldDeep : palette.surface3,
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: DnkColors.textSecondary,
        textColor: DnkColors.textPrimary,
        contentPadding: EdgeInsets.symmetric(horizontal: DnkSpacing.lg, vertical: 2),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surface2,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.md),
          side: BorderSide(color: palette.border),
        ),
        textStyle: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14.5,
          color: DnkColors.textPrimary,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: palette.surface3,
          borderRadius: BorderRadius.circular(DnkRadius.sm),
        ),
        textStyle: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 12.5, color: DnkColors.textPrimary),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ArchCurtainPageTransitionsBuilder(),
          TargetPlatform.iOS: ArchCurtainPageTransitionsBuilder(),
          TargetPlatform.macOS: ArchCurtainPageTransitionsBuilder(),
          TargetPlatform.windows: ArchCurtainPageTransitionsBuilder(),
          TargetPlatform.linux: ArchCurtainPageTransitionsBuilder(),
          TargetPlatform.fuchsia: ArchCurtainPageTransitionsBuilder(),
        },
      ),
    );
  }

  static TextTheme _textTheme(TextTheme base) {
    const family = 'BeVietnamPro';
    TextStyle s(double size, FontWeight w, {double h = 1.35, double? ls, Color? color}) => TextStyle(
          fontFamily: family,
          fontSize: size,
          fontWeight: w,
          height: h,
          letterSpacing: ls,
          color: color ?? DnkColors.textPrimary,
        );

    return base.copyWith(
      displayLarge: s(44, FontWeight.w800, h: 1.1, ls: -0.8),
      displayMedium: s(36, FontWeight.w800, h: 1.12, ls: -0.6),
      displaySmall: s(30, FontWeight.w700, h: 1.16, ls: -0.4),
      headlineLarge: s(26, FontWeight.w700, h: 1.2, ls: -0.3),
      headlineMedium: s(22, FontWeight.w700, h: 1.24, ls: -0.2),
      headlineSmall: s(19, FontWeight.w600, h: 1.28),
      titleLarge: s(17.5, FontWeight.w600, h: 1.3),
      titleMedium: s(15.5, FontWeight.w600, h: 1.32),
      titleSmall: s(14, FontWeight.w600, h: 1.32),
      bodyLarge: s(15.5, FontWeight.w400, h: 1.5, color: DnkColors.textPrimary),
      bodyMedium: s(14, FontWeight.w400, h: 1.5, color: DnkColors.textSecondary),
      bodySmall: s(12.5, FontWeight.w400, h: 1.45, color: DnkColors.textTertiary),
      labelLarge: s(14.5, FontWeight.w600, h: 1.2),
      labelMedium: s(12.8, FontWeight.w600, h: 1.2, color: DnkColors.textSecondary),
      labelSmall: s(11.5, FontWeight.w600, h: 1.2, color: DnkColors.textTertiary),
    );
  }

  /// Display serif used for the brand wordmark and ceremonial headings.
  static TextStyle brandDisplay(double size, {Color? color, FontWeight? weight}) => TextStyle(
        fontFamily: 'Playfair',
        fontSize: size,
        fontWeight: weight ?? FontWeight.w700,
        letterSpacing: 6.5,
        color: color ?? DnkColors.goldBright,
        fontVariations: [FontVariation('wght', 640)],
      );

  /// Small elegant serif used for ornamental labels (sheet titles, captions).
  ///
  /// Backed by **Playfair Display**. The family this helper is named for,
  /// Marcellus, was removed from the bundle: fontTools shows it lacks 86 of the
  /// glyphs Vietnamese needs — including `ơ`, `ư`, and every tone-marked vowel
  /// (`ử` in "Lịch sử", `ạ` in "Quản lý", `ả` in "Bảng quà tặng"). Those render
  /// as blank boxes on device. Playfair covers the full set.
  static TextStyle marcellus(double size, {Color? color}) => TextStyle(
        fontFamily: 'Playfair',
        fontSize: size,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.6,
        color: color ?? DnkColors.gold,
        fontVariations: const [FontVariation('wght', 600)],
      );
}
