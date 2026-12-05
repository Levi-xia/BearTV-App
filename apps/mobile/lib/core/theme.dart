import 'package:flutter/material.dart';

class AppColors {
  static const accent = Color(0xFF4EA8FF);
  static const accent2 = Color(0xFF00E5FF);
  static const text = Color(0xFFF2F6FF);
  static const textDim = Color(0xFFA8B3C7);
  static const bg = Color(0xFF04060D);
  static const cardBg = Color(0xFF0B1020);
  static const glass = Color(0x12FFFFFF);
  static const glassBorder = Color(0x24FFFFFF);
  static const hairline = Color(0x14FFFFFF);
  static const gold = Color(0xFFFFCE4D);
  static const live = Color(0xFF48E08A);
  static const focusInk = Color(0xFF04121F);

  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, accent2],
  );
}

const kMobileFontFallback = [
  'PingFang SC',
  'HarmonyOS Sans SC',
  'Microsoft YaHei',
  'Noto Sans CJK SC',
];

ThemeData buildMobileTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    brightness: Brightness.dark,
    primary: AppColors.accent,
    secondary: AppColors.accent2,
    surface: AppColors.cardBg,
    onSurface: AppColors.text,
    error: const Color(0xFFFF6B6B),
  );
  final baseTextTheme = Typography.material2021().white;
  final textTheme = baseTextTheme.copyWith(
    bodyLarge: baseTextTheme.bodyLarge?.copyWith(
      color: AppColors.text,
      fontSize: 16,
      height: 1.45,
    ),
    bodyMedium: baseTextTheme.bodyMedium?.copyWith(
      color: AppColors.text,
      fontSize: 15,
      height: 1.45,
    ),
    bodySmall: baseTextTheme.bodySmall?.copyWith(
      color: AppColors.textDim,
      fontSize: 13,
      height: 1.4,
    ),
    titleLarge: baseTextTheme.titleLarge?.copyWith(
      color: AppColors.text,
      fontSize: 23,
      fontWeight: FontWeight.w800,
    ),
    titleMedium: baseTextTheme.titleMedium?.copyWith(
      color: AppColors.text,
      fontSize: 18,
      fontWeight: FontWeight.w700,
    ),
    titleSmall: baseTextTheme.titleSmall?.copyWith(
      color: AppColors.text,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    ),
    labelLarge: baseTextTheme.labelLarge?.copyWith(
      color: AppColors.text,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    ),
    labelMedium: baseTextTheme.labelMedium?.copyWith(
      color: AppColors.text,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
    labelSmall: baseTextTheme.labelSmall?.copyWith(
      color: AppColors.textDim,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    ),
  );
  return ThemeData(
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    fontFamilyFallback: kMobileFontFallback,
    textTheme: textTheme,
    useMaterial3: true,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      foregroundColor: AppColors.text,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: AppColors.cardBg,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.glassBorder),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: const Color(0xF20B1020),
      indicatorColor: AppColors.accent.withValues(alpha: 0.18),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? AppColors.text
              : AppColors.textDim,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          fontSize: 13,
        ),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Color(0xF20B1020),
      indicatorColor: Color(0x334EA8FF),
      selectedIconTheme: IconThemeData(color: AppColors.accent),
      selectedLabelTextStyle: TextStyle(
        color: AppColors.text,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: AppColors.textDim,
        fontSize: 13,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 46),
        foregroundColor: AppColors.focusInk,
        backgroundColor: AppColors.accent,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 46),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.glass,
        side: const BorderSide(color: AppColors.glassBorder),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.accent2,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.glass,
      labelStyle: const TextStyle(color: AppColors.textDim),
      hintStyle: const TextStyle(color: Color(0x70A8B3C7)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.glassBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.accent2, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.hairline),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.accent2
            : AppColors.textDim,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.accent.withValues(alpha: 0.45)
            : AppColors.glass,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.glass,
      selectedColor: AppColors.accent.withValues(alpha: 0.22),
      side: const BorderSide(color: AppColors.glassBorder),
      labelStyle: const TextStyle(
        color: AppColors.text,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: AppColors.text,
      unselectedLabelColor: AppColors.textDim,
      indicatorColor: AppColors.accent2,
      dividerColor: AppColors.hairline,
      labelStyle: TextStyle(fontWeight: FontWeight.w800),
      unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w600),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.accent2,
      inactiveTrackColor: AppColors.glassBorder,
      thumbColor: AppColors.accent,
      overlayColor: Color(0x334EA8FF),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.hairline),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF11182A),
      elevation: 16,
      textStyle: const TextStyle(color: AppColors.text, fontSize: 15),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.glassBorder),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFF0B1020),
      modalBackgroundColor: Color(0xFF0B1020),
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Color(0x99000000),
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.accent2,
      linearTrackColor: AppColors.glassBorder,
    ),
  );
}
