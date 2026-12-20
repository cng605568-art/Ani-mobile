import 'package:material_ui/material_ui.dart';

/// The "Utilitarian Cinema" palette.
///
/// 92% monochrome. Depth comes from three surface steps separated by 1px
/// hairlines, never from shadows. The single accent colour is applied only to
/// playback progress, live status dots and primary play triggers; it lives in
/// the theme (see `AniPalette`) because the user can choose between two.
abstract final class AppColors {
  /// Pure OLED canvas.
  static const Color canvas = Color(0xFF000000);

  /// First elevation step: sheets, cards, top bar.
  static const Color surface1 = Color(0xFF0B0B0C);

  /// Second elevation step: pressed states, inputs, skeletons.
  static const Color surface2 = Color(0xFF141416);

  /// Crisp 1px separators.
  static const Color hairline = Color(0xFF222226);

  /// A slightly brighter hairline for focused/active outlines.
  static const Color hairlineStrong = Color(0xFF34343A);

  /// Primary text.
  static const Color text = Color(0xFFF4F4F6);

  /// Metadata, captions, inactive icons.
  static const Color muted = Color(0xFF7E7E8A);

  /// Disabled text, track backgrounds.
  static const Color faint = Color(0xFF4A4A52);

  /// Buffered portion of the scrub bar.
  static const Color buffered = Color(0xFF3A3A40);

  static const Color vermilion = Color(0xFFFF3B30);
  static const Color acidLime = Color(0xFFCCFF00);
}

/// Fixed corner radii. Sharp and intentional, never pill-shaped blobs.
abstract final class AppRadii {
  static const double badge = 4;
  static const double control = 6;
  static const BorderRadius badgeRadius = BorderRadius.all(Radius.circular(badge));
  static const BorderRadius controlRadius = BorderRadius.all(Radius.circular(control));
}

/// Spacing scale on a 4px grid.
abstract final class Gap {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}
