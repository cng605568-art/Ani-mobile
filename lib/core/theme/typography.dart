import 'dart:ui' show FontFeature;

import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_colors.dart';

/// Editorial type system: a tight geometric sans for words, tabular
/// monospace for anything numeric (episode numbers, timestamps, bitrates)
/// so digits never jitter as they change.
abstract final class AppType {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static String? get sansFamily => GoogleFonts.plusJakartaSans().fontFamily;

  static TextStyle sans({
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.text,
    double? letterSpacing,
    double? height,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height ?? 1.3,
      letterSpacing: letterSpacing ?? (size >= 18 ? -0.4 : -0.15),
    );
  }

  /// Large editorial titles (-0.4 tracking).
  static TextStyle title({double size = 22, Color color = AppColors.text, FontWeight weight = FontWeight.w700}) =>
      sans(size: size, weight: weight, color: color, letterSpacing: -0.4, height: 1.15);

  static TextStyle body({double size = 14, Color color = AppColors.text}) =>
      sans(size: size, weight: FontWeight.w400, color: color, height: 1.55, letterSpacing: -0.05);

  /// Monospace with tabular figures for numbers and terse system labels.
  static TextStyle mono({
    double size = 11,
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.muted,
    double letterSpacing = 0.4,
    double? height,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      height: height ?? 1.2,
      fontFeatures: _tabular,
    );
  }

  /// Uppercase section label, e.g. `TRENDING`.
  static TextStyle label({Color color = AppColors.muted}) =>
      mono(size: 10.5, weight: FontWeight.w600, color: color, letterSpacing: 1.4);
}
