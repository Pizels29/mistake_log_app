import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textMuted;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color success;
  final Color warning;
  final Color danger;

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? AppTheme.darkColors;

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceRaised,
    Color? border,
    Color? borderStrong,
    Color? text,
    Color? textMuted,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? success,
    Color? warning,
    Color? danger,
  }) => AppColors(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    text: text ?? this.text,
    textMuted: textMuted ?? this.textMuted,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    onAccent: onAccent ?? this.onAccent,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
  );

  @override
  AppColors lerp(covariant ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

class AppTheme {
  const AppTheme._();

  static const darkColors = AppColors(
    background: Color(0xFF0A0A0B),
    surface: Color(0xFF111113),
    surfaceRaised: Color(0xFF18181B),
    border: Color(0xFF232327),
    borderStrong: Color(0xFF34343A),
    text: Color(0xFFF4F4F5),
    textMuted: Color(0xFF8E8E95),
    accent: Color(0xFFF4F4F5),
    accentSoft: Color(0xFF202024),
    onAccent: Color(0xFF0A0A0B),
    success: Color(0xFF30D158),
    warning: Color(0xFFD99B26),
    danger: Color(0xFFE5484D),
  );

  static const lightColors = AppColors(
    background: Color(0xFFFAFAFA),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF3F3F5),
    border: Color(0xFFE5E5EA),
    borderStrong: Color(0xFFD0D0D7),
    text: Color(0xFF111113),
    textMuted: Color(0xFF6E6E76),
    accent: Color(0xFF111113),
    accentSoft: Color(0xFFEBEBEF),
    onAccent: Color(0xFFFFFFFF),
    success: Color(0xFF18794E),
    warning: Color(0xFFB45309),
    danger: Color(0xFFCD2B31),
  );

  static ThemeData dark() => _build(Brightness.dark, darkColors);
  static ThemeData light() => _build(Brightness.light, lightColors);

  static ThemeData _build(Brightness brightness, AppColors colors) {
    final isDark = brightness == Brightness.dark;
    final scheme =
        (isDark ? const ColorScheme.dark() : const ColorScheme.light())
            .copyWith(
              primary: colors.accent,
              onPrimary: colors.onAccent,
              primaryContainer: colors.accentSoft,
              onPrimaryContainer: colors.text,
              secondary: colors.text,
              onSecondary: colors.onAccent,
              secondaryContainer: colors.surfaceRaised,
              onSecondaryContainer: colors.text,
              tertiary: colors.textMuted,
              onTertiary: colors.surface,
              surface: colors.surface,
              onSurface: colors.text,
              onSurfaceVariant: colors.textMuted,
              surfaceContainerLowest: colors.background,
              surfaceContainerLow: colors.surface,
              surfaceContainer: colors.surfaceRaised,
              surfaceContainerHigh: colors.surfaceRaised,
              surfaceContainerHighest: colors.accentSoft,
              outline: colors.border,
              outlineVariant: colors.border,
              error: colors.danger,
              onError: Colors.white,
            );

    final base = ThemeData(
      brightness: brightness,
      useMaterial3: true,
      colorScheme: scheme,
    );

    const tabular = [FontFeature.tabularFigures()];

    final textTheme = base.textTheme
        .apply(bodyColor: colors.text, displayColor: colors.text)
        .copyWith(
          displaySmall: TextStyle(
            fontSize: 30,
            height: 1.12,
            fontWeight: FontWeight.w600,
            letterSpacing: -1.0,
            fontFeatures: tabular,
            color: colors.text,
          ),
          headlineMedium: TextStyle(
            fontSize: 23,
            height: 1.18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.65,
            fontFeatures: tabular,
            color: colors.text,
          ),
          headlineSmall: TextStyle(
            fontSize: 19,
            height: 1.24,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
            color: colors.text,
          ),
          titleLarge: TextStyle(
            fontSize: 16,
            height: 1.3,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.25,
            color: colors.text,
          ),
          titleMedium: TextStyle(
            fontSize: 14.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.15,
            color: colors.text,
          ),
          titleSmall: TextStyle(
            fontSize: 13,
            height: 1.35,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: colors.text,
          ),
          bodyLarge: TextStyle(
            fontSize: 15,
            height: 1.5,
            letterSpacing: -0.1,
            color: colors.text,
          ),
          bodyMedium: TextStyle(
            fontSize: 13.5,
            height: 1.5,
            letterSpacing: -0.05,
            color: colors.text,
          ),
          bodySmall: TextStyle(
            fontSize: 12,
            height: 1.45,
            color: colors.textMuted,
          ),
          labelLarge: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.05,
            color: colors.text,
          ),
          labelMedium: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.05,
            color: colors.textMuted,
          ),
          labelSmall: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.1,
            color: colors.textMuted,
          ),
        );

    final radius8 = BorderRadius.circular(8);
    final radius10 = BorderRadius.circular(10);
    final radius12 = BorderRadius.circular(12);

    return base.copyWith(
      scaffoldBackgroundColor: colors.background,
      extensions: [colors],
      textTheme: textTheme,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: colors.text.withValues(alpha: 0.04),
      hoverColor: colors.text.withValues(alpha: 0.03),
      focusColor: colors.text.withValues(alpha: 0.05),
      dividerColor: colors.border,
      disabledColor: colors.textMuted.withValues(alpha: 0.4),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.text,
        selectionColor: colors.text.withValues(alpha: 0.16),
        selectionHandleColor: colors.text,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        toolbarHeight: 54,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: colors.textMuted, size: 19),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        isDense: true,
        hintStyle: TextStyle(
          color: colors.textMuted.withValues(alpha: 0.72),
          fontSize: 13.5,
        ),
        labelStyle: TextStyle(color: colors.textMuted, fontSize: 13),
        floatingLabelStyle: TextStyle(
          color: colors.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        prefixIconColor: colors.textMuted,
        suffixIconColor: colors.textMuted,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: radius10,
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius10,
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius10,
          borderSide: BorderSide(color: colors.borderStrong, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius10,
          borderSide: BorderSide(color: colors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius10,
          borderSide: BorderSide(color: colors.danger, width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.onAccent,
          disabledBackgroundColor: colors.surfaceRaised,
          disabledForegroundColor: colors.textMuted,
          elevation: 0,
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: radius8),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.text,
          backgroundColor: colors.surface,
          side: BorderSide(color: colors.border),
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: radius8),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.text,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: radius8),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.textMuted,
          minimumSize: const Size(36, 36),
          shape: RoundedRectangleBorder(borderRadius: radius8),
        ),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: false,
        backgroundColor: colors.surface,
        selectedColor: colors.accent,
        disabledColor: colors.surfaceRaised,
        deleteIconColor: colors.textMuted,
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: colors.accent);
          }
          return BorderSide(color: colors.border);
        }),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        labelStyle: TextStyle(
          color: colors.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.05,
        ),
        secondaryLabelStyle: TextStyle(
          color: colors.onAccent,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.05,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.onAccent;
          return colors.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.accent;
          return colors.surfaceRaised;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return colors.border;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        side: BorderSide(color: colors.borderStrong, width: 1.3),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return colors.accent;
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(colors.onAccent),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: radius12,
          side: BorderSide(color: colors.border),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.border),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colors.textMuted,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        modalBackgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          side: BorderSide(color: colors.border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: radius10,
          side: BorderSide(color: colors.border),
        ),
        textStyle: textTheme.bodyMedium?.copyWith(fontSize: 13),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: isDark ? colors.surfaceRaised : colors.text,
        contentTextStyle: TextStyle(
          color: isDark ? colors.text : colors.surface,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: radius8,
          side: BorderSide(
            color: isDark ? colors.borderStrong : Colors.transparent,
          ),
        ),
        insetPadding: const EdgeInsets.all(16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.text,
        linearTrackColor: colors.surfaceRaised,
        circularTrackColor: colors.surfaceRaised,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.accentSoft,
        indicatorShape: RoundedRectangleBorder(borderRadius: radius8),
        height: 60,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 20,
            color: states.contains(WidgetState.selected)
                ? colors.text
                : colors.textMuted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            letterSpacing: -0.05,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? colors.text
                : colors.textMuted,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colors.background,
        indicatorColor: colors.accentSoft,
        indicatorShape: RoundedRectangleBorder(borderRadius: radius8),
        selectedIconTheme: IconThemeData(color: colors.text, size: 20),
        unselectedIconTheme: IconThemeData(color: colors.textMuted, size: 20),
        selectedLabelTextStyle: TextStyle(
          color: colors.text,
          fontSize: 11.5,
          letterSpacing: -0.05,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: colors.textMuted,
          fontSize: 11.5,
          letterSpacing: -0.05,
          fontWeight: FontWeight.w500,
        ),
        minWidth: 76,
        labelType: NavigationRailLabelType.all,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.textMuted,
        textColor: colors.text,
        shape: RoundedRectangleBorder(borderRadius: radius10),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.surfaceRaised,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colors.border),
        ),
        textStyle: TextStyle(color: colors.text, fontSize: 11.5),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(
          colors.textMuted.withValues(alpha: 0.3),
        ),
        radius: const Radius.circular(8),
        thickness: WidgetStateProperty.all(5),
      ),
    );
  }
}
