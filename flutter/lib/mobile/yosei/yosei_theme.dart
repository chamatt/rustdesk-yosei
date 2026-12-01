import 'dart:ui';

import 'package:flutter/material.dart';

/// Yosei-inspired obsidian + frosted glass iOS design tokens.
class YoseiColors {
  YoseiColors._();

  static const Color bg = Color(0xFF090A0D);
  static const Color bgElevated = Color(0xFF111319);
  static const Color card = Color(0xFF151821);
  static const Color cardHover = Color(0xFF1C202B);
  static const Color glassFill = Color(0xC4161922);
  static const Color glassStrong = Color(0xDF141720);
  static const Color border = Color(0x1AFFFFFF);
  static const Color borderStrong = Color(0x2EFFFFFF);

  // Yosei bronze accent & crisp neutrals
  static const Color bronze = Color(0xFFD69B66);
  static const Color bronzeSoft = Color(0x2AD69B66);
  static const Color textPrimary = Color(0xFFF6F7F9);
  static const Color textSecondary = Color(0xFFA0A6B4);
  static const Color textMuted = Color(0xFF6B7180);
  static const Color online = Color(0xFF34D399);
  static const Color danger = Color(0xFFF87171);
  static const Color primaryButtonBg = Color(0xFFF4F5F7);
  static const Color primaryButtonFg = Color(0xFF0A0B0E);
}

class YoseiGlass extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final double blur;
  final Border? border;

  const YoseiGlass({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.padding,
    this.color,
    this.blur = 24,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: color ?? YoseiColors.glassFill,
            borderRadius: BorderRadius.circular(borderRadius),
            border: border ?? Border.all(color: YoseiColors.borderStrong, width: 0.75),
          ),
          child: child,
        ),
      ),
    );
  }
}

ThemeData buildYoseiIOSTheme(ThemeData base) {
  return base.copyWith(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: YoseiColors.bg,
    canvasColor: YoseiColors.bg,
    cardColor: YoseiColors.card,
    dialogBackgroundColor: YoseiColors.bgElevated,
    dividerColor: YoseiColors.border,
    primaryColor: YoseiColors.bronze,
    colorScheme: const ColorScheme.dark(
      primary: YoseiColors.bronze,
      secondary: YoseiColors.bronze,
      surface: YoseiColors.card,
      onPrimary: YoseiColors.primaryButtonFg,
      onSurface: YoseiColors.textPrimary,
      error: YoseiColors.danger,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: YoseiColors.bg,
      foregroundColor: YoseiColors.textPrimary,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: YoseiColors.textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: YoseiColors.bgElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: YoseiColors.bgElevated,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: YoseiColors.borderStrong, width: 0.8),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: YoseiColors.card,
      hintStyle: const TextStyle(color: YoseiColors.textMuted),
      labelStyle: const TextStyle(color: YoseiColors.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: YoseiColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: YoseiColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: YoseiColors.bronze, width: 1.2),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: YoseiColors.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: YoseiColors.borderStrong, width: 0.8),
      ),
      textStyle: const TextStyle(
        color: YoseiColors.textPrimary,
        fontSize: 14,
        fontWeight: FontWeight.w500,
      ),
    ),
    listTileTheme: ListTileThemeData(
      textColor: YoseiColors.textPrimary,
      iconColor: YoseiColors.bronze,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return YoseiColors.primaryButtonFg;
        }
        return YoseiColors.textSecondary;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return YoseiColors.bronze;
        }
        return YoseiColors.cardHover;
      }),
      trackOutlineColor: WidgetStateProperty.all(YoseiColors.borderStrong),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return YoseiColors.bronze;
        }
        return Colors.transparent;
      }),
      checkColor: WidgetStateProperty.all(YoseiColors.primaryButtonFg),
      side: const BorderSide(color: YoseiColors.borderStrong, width: 1.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return YoseiColors.bronze;
        }
        return YoseiColors.textMuted;
      }),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: YoseiColors.bronze,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: YoseiColors.primaryButtonBg,
        foregroundColor: YoseiColors.primaryButtonFg,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: YoseiColors.textPrimary,
        side: const BorderSide(color: YoseiColors.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: YoseiColors.bronze,
      linearTrackColor: YoseiColors.cardHover,
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: YoseiColors.bronze,
      inactiveTrackColor: YoseiColors.cardHover,
      thumbColor: YoseiColors.primaryButtonBg,
      overlayColor: YoseiColors.bronzeSoft,
    ),
    iconTheme: const IconThemeData(color: YoseiColors.textPrimary),
  );
}
