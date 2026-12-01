import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/tasks/data/services/exercise_push.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/task_view_models.dart';
import 'package:ai_tutor/l10n/generated/app_localizations.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'display_preferences.dart';
import 'navigation/app_router.dart';

class AiTutorApp extends ConsumerWidget {
  const AiTutorApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(displayPreferencesProvider);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => context.copy.title,
      theme: tutorTheme(Brightness.light),
      darkTheme: tutorTheme(Brightness.dark),
      themeMode: preferences.dark ? ThemeMode.dark : ThemeMode.light,
      locale: preferences.chinese
          ? const Locale('zh', 'HK')
          : const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(appRouterProvider),
      builder: (_, child) => _ExerciseCompletion(child: child!),
    );
  }
}

class _ExerciseCompletion extends ConsumerWidget {
  const _ExerciseCompletion({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(identitySessionProvider);
    ref.listen(exercisePushEventsProvider, (_, event) {
      if (!event.hasValue || session.workspaceIsParent != true) return;
      ref.invalidate(exerciseDraftJobsProvider(session));
      ref.invalidate(householdTasksProvider(session));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.copy.exerciseFinishedNotice)),
      );
    });
    return child;
  }
}
