import 'package:client/core/theme/app_pallete.dart';
import 'package:client/core/theme/status_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTheme {
  static const fontFamily = 'BeVietnamPro';

  static OutlineInputBorder _border(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderSide: BorderSide(color: color, width: width),
        borderRadius: BorderRadius.circular(12),
      );

  static ThemeData _build({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required Color background,
    required Color surface,
    required Color border,
    required Color inputBorder,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final isDark = brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
    );
    final textTheme = base.textTheme
        .apply(bodyColor: textPrimary, displayColor: textPrimary)
        .copyWith(
          headlineSmall: base.textTheme.headlineSmall?.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: textPrimary,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            color: textPrimary,
          ),
          bodySmall: base.textTheme.bodySmall?.copyWith(
            fontSize: 13,
            color: textSecondary,
          ),
          // Material 3 mac dinh 11px; toi thieu 12px theo ui-design.md.
          labelSmall: base.textTheme.labelSmall?.copyWith(fontSize: 12),
        );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const buttonText = TextStyle(
      fontFamily: fontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
    );

    return base.copyWith(
      extensions: [isDark ? StatusColors.dark : StatusColors.light],
      textTheme: textTheme,
      scaffoldBackgroundColor: background,
      dividerColor: border,
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarBrightness: brightness,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: surface,
          systemNavigationBarIconBrightness: isDark
              ? Brightness.light
              : Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: TextStyle(color: textSecondary, fontSize: 15),
        labelStyle: TextStyle(color: textSecondary),
        enabledBorder: _border(inputBorder),
        focusedBorder: _border(colorScheme.primary, width: 1.5),
        errorBorder: _border(colorScheme.error),
        focusedErrorBorder: _border(colorScheme.error, width: 1.5),
        border: _border(inputBorder),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          elevation: 0,
          minimumSize: const Size(64, 52),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          minimumSize: const Size(64, 52),
          side: BorderSide(color: inputBorder),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          textStyle: buttonText.copyWith(fontSize: 14),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        // Che do toi: chip dang chon dung mau nhan sang, tranh navy chim vao nen
        selectedColor: isDark ? colorScheme.primary : Pallete.navy,
        side: BorderSide(color: inputBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: textPrimary,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: isDark ? colorScheme.onPrimary : Colors.white,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 72,
        indicatorColor: isDark ? Pallete.navySoft : Pallete.primarySoft,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? colorScheme.primary
                : textSecondary,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? colorScheme.primary
                : textSecondary,
          ),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: colorScheme.primary,
        unselectedItemColor: textSecondary,
        selectedLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2A3B55) : Pallete.navy,
        contentTextStyle: const TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
      ),
    );
  }

  static final lightThemeMode = _build(
    brightness: Brightness.light,
    colorScheme: const ColorScheme.light(
      primary: Pallete.primary,
      onPrimary: Pallete.whiteColor,
      primaryContainer: Pallete.primarySoft,
      onPrimaryContainer: Pallete.primary,
      secondary: Pallete.success,
      onSecondary: Pallete.whiteColor,
      secondaryContainer: Pallete.successSoft,
      onSecondaryContainer: Pallete.success,
      tertiary: Pallete.navy,
      onTertiary: Pallete.whiteColor,
      tertiaryContainer: Color(0xFFE8EDF5),
      onTertiaryContainer: Pallete.navy,
      errorContainer: Color(0xFFFDECEC),
      onErrorContainer: Color(0xFF8E1F24),
      surface: Pallete.whiteColor,
      surfaceContainerLowest: Pallete.whiteColor,
      surfaceContainerLow: Color(0xFFFAFBFD),
      surfaceContainer: Pallete.whiteColor,
      surfaceContainerHigh: Pallete.surfaceMuted,
      surfaceContainerHighest: Color(0xFFE9EEF5),
      onSurface: Pallete.textPrimary,
      onSurfaceVariant: Pallete.textSecondary,
      outline: Pallete.inputBorder,
      outlineVariant: Pallete.borderLight,
      error: Pallete.danger,
    ),
    background: Pallete.lightBackground,
    surface: Pallete.whiteColor,
    border: Pallete.borderLight,
    inputBorder: Pallete.inputBorder,
    textPrimary: Pallete.textPrimary,
    textSecondary: Pallete.textSecondary,
  );

  static final darkThemeMode = _build(
    brightness: Brightness.dark,
    colorScheme: const ColorScheme.dark(
      primary: Pallete.darkPrimary,
      onPrimary: Pallete.backgroundColor,
      primaryContainer: Pallete.navySoft,
      onPrimaryContainer: Pallete.darkOnPrimaryContainer,
      secondary: Pallete.brandGreen,
      onSecondary: Pallete.navy,
      tertiary: Pallete.navySoft,
      onTertiary: Pallete.whiteColor,
      tertiaryContainer: Pallete.navySoft,
      onTertiaryContainer: Pallete.whiteColor,
      errorContainer: Color(0xFF4A1C22),
      onErrorContainer: Color(0xFFFFD9DB),
      surface: Pallete.cardColor,
      surfaceContainerLowest: Pallete.backgroundColor,
      surfaceContainerLow: Color(0xFF142238),
      surfaceContainer: Pallete.cardColor,
      surfaceContainerHigh: Pallete.navySoft,
      surfaceContainerHighest: Color(0xFF2A3B55),
      onSurface: Pallete.whiteColor,
      onSurfaceVariant: Pallete.subtitleText,
      outline: Pallete.darkInputBorder,
      outlineVariant: Pallete.borderColor,
      error: Color(0xFFF2777B),
    ),
    background: Pallete.backgroundColor,
    surface: Pallete.cardColor,
    border: Pallete.borderColor,
    inputBorder: Pallete.darkInputBorder,
    textPrimary: Pallete.whiteColor,
    textSecondary: Pallete.subtitleText,
  );
}
