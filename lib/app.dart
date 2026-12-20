import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router/app_router.dart';
import 'core/storage/settings_repository.dart';
import 'core/theme/app_theme.dart';

class AniApp extends ConsumerWidget {
  const AniApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    final theme = AppTheme.build(accent.color);

    return MaterialApp.router(
      title: 'Ani',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      routerConfig: router,
    );
  }
}
