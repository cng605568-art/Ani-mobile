enum SkipType {
  op,
  ed,
  recap;

  static SkipType? parse(String? v) => switch (v) {
        'op' || 'mixed-op' => SkipType.op,
        'ed' || 'mixed-ed' => SkipType.ed,
        'recap' => SkipType.recap,
        _ => null,
      };

  String get buttonLabel => switch (this) {
        SkipType.op => 'SKIP OP',
        SkipType.ed => 'SKIP ED',
        SkipType.recap => 'SKIP RECAP',
      };
}

/// An opening/ending window from AniSkip.
class SkipInterval {
  const SkipInterval({required this.type, required this.start, required this.end});

  final SkipType type;
  final Duration start;
  final Duration end;

  /// Show the button while inside the window, but not in its final second
  /// (by then skipping is pointless).
  bool isActiveAt(Duration position) =>
      position >= start && position < end - const Duration(seconds: 1);
}
