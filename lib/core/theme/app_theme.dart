import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';
import 'typography.dart';

/// The single surgical accent, carried as a theme extension so widgets read
/// it with `context.accent` and the user can switch it in settings.
@immutable
class AniPalette extends ThemeExtension<AniPalette> {
  const AniPalette({required this.accent, required this.onAccent});

  final Color accent;

  /// Text/icon colour that sits on top of [accent].
  final Color onAccent;

  @override
  AniPalette copyWith({Color? accent, Color? onAccent}) =>
      AniPalette(accent: accent ?? this.accent, onAccent: onAccent ?? this.onAccent);

  @override
  AniPalette lerp(ThemeExtension<AniPalette>? other, double t) {
    if (other is! AniPalette) return this;
    return AniPalette(
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      onAccent: Color.lerp(onAccent, other.onAccent, t) ?? onAccent,
    );
  }
}

extension AniThemeContext on BuildContext {
  AniPalette get palette =>
      Theme.of(this).extension<AniPalette>() ??
      const AniPalette(accent: AppColors.vermilion, onAccent: AppColors.text);

  Color get accent => palette.accent;
  Color get onAccent => palette.onAccent;
}

/// Anti-slop theme: OLED black, hairlines instead of shadows, zero
/// elevation, tight radii and no default Material purple anywhere.
abstract final class AppTheme {
  static ThemeData build(Color accent) {
    final onAccent = accent.computeLuminance() > 0.45 ? AppColors.canvas : AppColors.text;
    const hairlineSide = BorderSide(color: AppColors.hairline);

    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.text,
      onPrimary: AppColors.canvas,
      primaryContainer: AppColors.surface2,
      onPrimaryContainer: AppColors.text,
      secondary: accent,
      onSecondary: onAccent,
      secondaryContainer: AppColors.surface2,
      onSecondaryContainer: AppColors.text,
      tertiary: AppColors.muted,
      onTertiary: AppColors.canvas,
      error: accent,
      onError: onAccent,
      surface: AppColors.surface1,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.muted,
      surfaceContainerLowest: AppColors.canvas,
      surfaceContainerLow: AppColors.surface1,
      surfaceContainer: AppColors.surface1,
      surfaceContainerHigh: AppColors.surface2,
      surfaceContainerHighest: AppColors.surface2,
      outline: AppColors.hairlineStrong,
      outlineVariant: AppColors.hairline,
      shadow: AppColors.canvas,
      scrim: AppColors.canvas,
      inverseSurface: AppColors.text,
      onInverseSurface: AppColors.canvas,
      inversePrimary: AppColors.canvas,
      surfaceTint: const Color(0x00000000),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      fontFamily: AppType.sansFamily,
      scaffoldBackgroundColor: AppColors.canvas,
      canvasColor: AppColors.canvas,
      dividerColor: AppColors.hairline,
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x0FFFFFFF),
      hoverColor: const Color(0x0AFFFFFF),
      focusColor: const Color(0x14FFFFFF),
      splashColor: const Color(0x00000000),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      extensions: [AniPalette(accent: accent, onAccent: onAccent)],
      iconTheme: const IconThemeData(color: AppColors.text, size: 20),
      dividerTheme: const DividerThemeData(color: AppColors.hairline, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: AppColors.hairline,
        circularTrackColor: const Color(0x00000000),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.28),
        selectionHandleColor: accent,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.surface2,
        contentTextStyle: AppType.mono(size: 11.5, color: AppColors.text),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.controlRadius, side: hairlineSide),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface1,
        modalBackgroundColor: AppColors.surface1,
        surfaceTintColor: Color(0x00000000),
        elevation: 0,
        modalElevation: 0,
        showDragHandle: false,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.control)),
          side: hairlineSide,
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.surface1,
        surfaceTintColor: Color(0x00000000),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.controlRadius, side: hairlineSide),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: const BoxDecoration(
          color: AppColors.surface2,
          borderRadius: AppRadii.badgeRadius,
          border: Border.fromBorderSide(hairlineSide),
        ),
        textStyle: AppType.mono(size: 10.5, color: AppColors.text),
      ),
      scrollbarTheme: const ScrollbarThemeData(
        thickness: WidgetStatePropertyAll(2),
        thumbColor: WidgetStatePropertyAll(AppColors.hairlineStrong),
        radius: Radius.circular(1),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        isDense: true,
        filled: true,
        fillColor: AppColors.surface1,
        hintStyle: AppType.sans(size: 14, color: AppColors.faint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: const OutlineInputBorder(borderRadius: AppRadii.controlRadius, borderSide: hairlineSide),
        enabledBorder: const OutlineInputBorder(borderRadius: AppRadii.controlRadius, borderSide: hairlineSide),
        focusedBorder: const OutlineInputBorder(
          borderRadius: AppRadii.controlRadius,
          borderSide: BorderSide(color: AppColors.hairlineStrong),
        ),
      ),
    );
  }
}
