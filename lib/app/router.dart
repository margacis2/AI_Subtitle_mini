import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/about/presentation/about_screen.dart';
import '../features/batch_queue/presentation/batch_queue_screen.dart';
import '../features/cloud_ai/presentation/cloud_server_screen.dart';
import '../features/colab/presentation/colab_transcription_screen.dart';
import '../features/diagnostics/presentation/diagnostics_screen.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/language_packs/presentation/language_packs_screen.dart';
import '../features/library/presentation/library_screen.dart';
import '../features/media_import/presentation/new_project_screen.dart';
import '../features/model_library/presentation/model_library_screen.dart';
import '../features/settings/presentation/app_language_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/splash/presentation/splash_screen.dart';
import '../features/subtitle_editor/presentation/subtitle_editor_screen.dart';
import '../features/translation/presentation/translate_screen.dart';

CustomTransitionPage<void> _warmPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

final GoRouter appRouter = GoRouter(
  initialLocation: '/splash',
  routes: [
    GoRoute(
      path: '/splash',
      pageBuilder: (context, state) => _warmPage(state, const SplashScreen()),
    ),
    GoRoute(
      path: '/app-language',
      pageBuilder: (context, state) {
        final onboarding = state.uri.queryParameters['onboarding'] == '1';
        return _warmPage(state, AppLanguageScreen(isOnboarding: onboarding));
      },
    ),
    GoRoute(
      path: '/home',
      pageBuilder: (context, state) => _warmPage(state, const HomeScreen()),
    ),
    GoRoute(
      path: '/library',
      pageBuilder: (context, state) => _warmPage(state, const LibraryScreen()),
    ),
    GoRoute(
      path: '/new-project',
      pageBuilder: (context, state) => _warmPage(state, const NewProjectScreen()),
    ),
    GoRoute(
      path: '/editor/:id',
      pageBuilder: (context, state) {
        final projectId = state.pathParameters['id'] ?? '';
        return _warmPage(state, SubtitleEditorScreen(projectId: projectId));
      },
    ),
    GoRoute(
      path: '/translate',
      pageBuilder: (context, state) => _warmPage(state, const TranslateScreen()),
    ),
    GoRoute(
      path: '/models',
      pageBuilder: (context, state) => _warmPage(state, const ModelLibraryScreen()),
    ),
    GoRoute(
      path: '/language-packs',
      pageBuilder: (context, state) => _warmPage(state, const LanguagePacksScreen()),
    ),
    GoRoute(
      path: '/batch-queue',
      pageBuilder: (context, state) => _warmPage(state, const BatchQueueScreen()),
    ),
    GoRoute(
      path: '/cloud-server',
      pageBuilder: (context, state) => _warmPage(state, const CloudServerScreen()),
    ),
    GoRoute(
      path: '/colab',
      pageBuilder: (context, state) => _warmPage(state, const ColabTranscriptionScreen()),
    ),
    GoRoute(
      path: '/history',
      pageBuilder: (context, state) => _warmPage(state, const HistoryScreen()),
    ),
    GoRoute(
      path: '/diagnostics',
      pageBuilder: (context, state) => _warmPage(state, const DiagnosticsScreen()),
    ),
    GoRoute(
      path: '/settings',
      pageBuilder: (context, state) => _warmPage(state, const SettingsScreen()),
    ),
    GoRoute(
      path: '/about',
      pageBuilder: (context, state) => _warmPage(state, const AboutScreen()),
    ),
  ],
);
