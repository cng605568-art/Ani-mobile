import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/stream_source.dart';
import '../constants/api_endpoints.dart';
import '../constants/app_colors.dart';
import 'preferences.dart';

enum ViewMode {
  grid,
  list;

  static ViewMode parse(String? v) => v == 'list' ? ViewMode.list : ViewMode.grid;
}

enum AccentChoice {
  vermilion,
  lime;

  Color get color => this == AccentChoice.lime ? AppColors.acidLime : AppColors.vermilion;

  String get label => this == AccentChoice.lime ? 'ACID LIME' : 'VERMILION';

  static AccentChoice parse(String? v) =>
      v == 'lime' ? AccentChoice.lime : AccentChoice.vermilion;
}

/// Quality ladders offered in settings.
const List<int> kQualityOptions = [1080, 720, 480, 360];

class AppSettings {
  const AppSettings({
    this.instantResumeOnLaunch = false,
    this.viewMode = ViewMode.grid,
    this.translation = Translation.sub,
    this.preferredQuality = 1080,
    this.cacheQuality = 720,
    this.accent = AccentChoice.vermilion,
    this.autoNext = true,
    this.autoSkipOp = false,
    this.boostByDefault = false,
    this.providerConfigUrl = ApiEndpoints.defaultProviderConfigUrl,
  });

  /// `ani-cli -c` on mobile: skip Home on cold launch and resume playback.
  final bool instantResumeOnLaunch;
  final ViewMode viewMode;
  final Translation translation;
  final int preferredQuality;

  /// Commute Mode downloads default lower to save storage.
  final int cacheQuality;
  final AccentChoice accent;
  final bool autoNext;
  final bool autoSkipOp;

  /// Start every episode at 200% software gain.
  final bool boostByDefault;
  final String providerConfigUrl;

  AppSettings copyWith({
    bool? instantResumeOnLaunch,
    ViewMode? viewMode,
    Translation? translation,
    int? preferredQuality,
    int? cacheQuality,
    AccentChoice? accent,
    bool? autoNext,
    bool? autoSkipOp,
    bool? boostByDefault,
    String? providerConfigUrl,
  }) {
    return AppSettings(
      instantResumeOnLaunch: instantResumeOnLaunch ?? this.instantResumeOnLaunch,
      viewMode: viewMode ?? this.viewMode,
      translation: translation ?? this.translation,
      preferredQuality: preferredQuality ?? this.preferredQuality,
      cacheQuality: cacheQuality ?? this.cacheQuality,
      accent: accent ?? this.accent,
      autoNext: autoNext ?? this.autoNext,
      autoSkipOp: autoSkipOp ?? this.autoSkipOp,
      boostByDefault: boostByDefault ?? this.boostByDefault,
      providerConfigUrl: providerConfigUrl ?? this.providerConfigUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'instantResume': instantResumeOnLaunch,
        'viewMode': viewMode.name,
        'translation': translation.name,
        'quality': preferredQuality,
        'cacheQuality': cacheQuality,
        'accent': accent.name,
        'autoNext': autoNext,
        'autoSkipOp': autoSkipOp,
        'boost': boostByDefault,
        'providerConfigUrl': providerConfigUrl,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    const d = AppSettings();
    final url = (j['providerConfigUrl'] as String?)?.trim();
    return AppSettings(
      instantResumeOnLaunch: (j['instantResume'] as bool?) ?? d.instantResumeOnLaunch,
      viewMode: ViewMode.parse(j['viewMode'] as String?),
      translation: Translation.parse(j['translation'] as String?),
      preferredQuality: (j['quality'] as int?) ?? d.preferredQuality,
      cacheQuality: (j['cacheQuality'] as int?) ?? d.cacheQuality,
      accent: AccentChoice.parse(j['accent'] as String?),
      autoNext: (j['autoNext'] as bool?) ?? d.autoNext,
      autoSkipOp: (j['autoSkipOp'] as bool?) ?? d.autoSkipOp,
      boostByDefault: (j['boost'] as bool?) ?? d.boostByDefault,
      providerConfigUrl: (url == null || url.isEmpty) ? d.providerConfigUrl : url,
    );
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final raw = ref.read(sharedPreferencesProvider).getString(PrefKeys.settings);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
    } catch (_) {
      return const AppSettings();
    }
  }

  void update(AppSettings Function(AppSettings current) change) {
    state = change(state);
    ref.read(sharedPreferencesProvider).setString(PrefKeys.settings, jsonEncode(state.toJson()));
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
