import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_tutor/core/navigation/workspace_screen.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/core/navigation/paths.dart';
import 'package:ai_tutor/features/characters/presentation/views/character_lookup_page.dart';
import 'package:ai_tutor/features/learning/data/models/practice_contract.dart';
import 'package:ai_tutor/features/learning/presentation/views/child_content.dart';
import 'package:ai_tutor/features/learning/presentation/views/practice_player.dart';
import 'package:ai_tutor/features/learning/presentation/views/child_today.dart';
import 'package:ai_tutor/features/tasks/presentation/views/task_library.dart';
import 'package:ai_tutor/features/tasks/presentation/views/exercise_author_page.dart';
import 'package:ai_tutor/features/tasks/presentation/views/exercise_exit_guard.dart';
import 'package:ai_tutor/features/tasks/presentation/views/dictation_player.dart';
import 'package:ai_tutor/features/tasks/presentation/views/english_player.dart';
import 'package:ai_tutor/features/tasks/presentation/views/dictation_paper_page.dart';
import 'package:ai_tutor/features/progress/presentation/views/progress_report.dart';
import 'package:ai_tutor/features/progress/data/models/progress_contract.dart';
import 'package:ai_tutor/features/progress/presentation/views/progress_screen.dart';
import 'package:ai_tutor/features/tutor/presentation/views/tutor_chat_page.dart';
import 'package:ai_tutor/features/tutor/presentation/views/tutor_chat_history.dart';
import 'package:ai_tutor/features/tutor/presentation/view_models/tutor_chat_view_model.dart';
import 'package:ai_tutor/core/ui/design.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/core/ui/workspace_content.dart';

import 'workspace_actions.dart';

import 'package:ai_tutor/features/auth/presentation/views/workspace_controls.dart';

import 'package:ai_tutor/features/settings/presentation/views/parent_child_panel.dart';
import 'package:ai_tutor/features/tasks/presentation/views/parent_tasks.dart';

class WorkspaceShell extends ConsumerStatefulWidget {
  const WorkspaceShell({
    super.key,
    required this.screen,
    required this.child,
    required this.identity,
    this.settingsBackPath,
    this.dictationGuard,
  });
  final WorkspaceScreen? screen;
  final Widget child;
  final IdentitySession identity;
  final String? settingsBackPath;
  final ExerciseExitGuard? dictationGuard;

  @override
  ConsumerState<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends ConsumerState<WorkspaceShell> {
  final _actions = ValueNotifier<List<Widget>>(const []);
  final _floatingAction = ValueNotifier<Widget?>(null);
  bool _drawerOpen = true;

  WorkspaceScreen? get screen => widget.screen;
  IdentitySession get identity => widget.identity;
  String? get settingsBackPath => widget.settingsBackPath;
  ExerciseExitGuard? get dictationGuard => widget.dictationGuard;

  @override
  void dispose() {
    _actions.value = const [];
    _actions.dispose();
    _floatingAction.value = null;
    _floatingAction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: identity,
    builder: (context, _) => _buildShell(context),
  );

  Widget _buildShell(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final phone = width < compactWidth;
    final showDrawer = !phone && _drawerOpen;
    final tutorChild =
        screen == WorkspaceScreen.tutor && identity.workspaceIsParent == false
        ? identity.actor?.childId
        : null;
    final expandedRail = width >= (tutorChild == null ? desktopWidth : 1200);
    final tutorInline =
        width -
            (!showDrawer
                ? 0
                : expandedRail
                ? 232
                : 88) >=
        tutorHistoryBreakpoint;
    final tutor = tutorChild == null
        ? null
        : tutorChatViewModelProvider(identity, tutorChild);
    final tutorHeader = tutor == null
        ? null
        : ref.watch(
            tutor.select(
              (view) => (
                view.conversation?.summary,
                view.historyPanel,
                view.busy,
                view.restoring,
              ),
            ),
          );
    final workspace = screen == WorkspaceScreen.libraryAssignments
        ? null
        : screen?.workspace;
    final backPath = workspace?.path ?? settingsBackPath;
    final c = context.copy;
    final isParent = identity.workspaceIsParent ?? screen?.isParent ?? true;
    final routes = WorkspaceScreen.workspaces
        .where((route) => route.isParent == isParent)
        .toList();
    final leading = [
      if (!phone)
        IconButton(
          tooltip: showDrawer ? c.hideNavigation : c.showNavigation,
          icon: Icon(showDrawer ? Icons.menu_open : Icons.menu),
          onPressed: () => setState(() => _drawerOpen = !_drawerOpen),
        ),
      if (tutor != null)
        Builder(
          builder: (context) => IconButton(
            tooltip: tutorInline && tutorHeader!.$2
                ? c.tutorChatHideHistory
                : c.tutorChatShowHistory,
            icon: const Icon(Icons.view_sidebar_outlined),
            onPressed: () => tutorInline
                ? ref.read(tutor.notifier).showHistory(!tutorHeader!.$2)
                : Scaffold.of(context).openDrawer(),
          ),
        )
      else if (backPath != null)
        BackButton(
          onPressed: () {
            if (screen == WorkspaceScreen.dictation &&
                dictationGuard?.confirm != null) {
              dictationGuard!.mayExit();
            } else {
              _backToWorkspace(context, backPath);
            }
          },
        ),
    ];
    return Scaffold(
      drawerEnableOpenDragGesture: false,
      drawer: tutorChild != null && !tutorInline
          ? TutorHistoryDrawer(session: identity, child: tutorChild)
          : null,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: leading.length > 1 ? 96 : null,
        leading: switch (leading) {
          [] => null,
          [final button] => button,
          _ => Row(
            children: [
              for (final button in leading) SizedBox(width: 48, child: button),
            ],
          ),
        },
        title: SelectionArea(
          child: Text(
            GoRouterState.of(context).uri.path == familyAccessPath
                ? c.familyAccessTitle
                : settingsBackPath != null
                ? c.childProfile
                : tutorHeader?.$1 != null && !tutorInline
                ? tutorConversationTitle(context, tutorHeader!.$1!)
                : _pageTitle(context, screen),
            maxLines: tutor == null ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        toolbarHeight: MediaQuery.textScalerOf(context).scale(20) > 30
            ? 80
            : kToolbarHeight,
        titleSpacing: phone && leading.isEmpty ? 18 : 10,
        shape: Border(bottom: BorderSide(color: context.color.outlineVariant)),
        actions: [
          if (tutor != null && (!tutorInline || !tutorHeader!.$2))
            IconButton(
              tooltip: c.tutorChatNew,
              icon: const Icon(Icons.edit_square),
              onPressed: tutorHeader!.$3 || tutorHeader.$4
                  ? null
                  : () => newTutorChat(
                      context,
                      ref.read(tutor),
                      ref.read(tutor.notifier),
                    ),
            ),
          if (screen == WorkspaceScreen.overview &&
              identity.workspaceIsParent == true)
            WorkspaceSwitchControl(session: identity, compact: true),
          if (screen == WorkspaceScreen.today)
            if (width < MediaQuery.textScalerOf(context).scale(350))
              IconButton(
                tooltip: c.myProgress,
                icon: const Icon(Icons.insights_outlined),
                onPressed: () => context.push(WorkspaceScreen.progress.path),
              )
            else
              TextButton.icon(
                icon: const Icon(Icons.insights_outlined),
                label: Text(c.myProgress),
                onPressed: () => context.push(WorkspaceScreen.progress.path),
              ),
          if (screen == WorkspaceScreen.dictation ||
              screen == WorkspaceScreen.player ||
              screen == WorkspaceScreen.exercise ||
              screen == WorkspaceScreen.dictationPaper)
            ValueListenableBuilder(
              valueListenable: _actions,
              builder: (_, actions, _) => Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ),
          if (screen == WorkspaceScreen.tasks)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Tooltip(
                message: c.exerciseCreate,
                child: width < MediaQuery.textScalerOf(context).scale(340)
                    ? IconButton(
                        onPressed: () =>
                            context.push(WorkspaceScreen.exercise.path),
                        icon: const Icon(Icons.add),
                      )
                    : FilledButton.icon(
                        onPressed: () =>
                            context.push(WorkspaceScreen.exercise.path),
                        icon: const Icon(Icons.add),
                        label: Text(c.createActivity),
                      ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: phone && backPath == null
          ? SafeArea(
              top: false,
              child: SelectionArea(
                child: _Navigation(
                  routes: routes,
                  active: screen?.workspace ?? screen,
                  includeSettings: true,
                  bottom: true,
                ),
              ),
            )
          : null,
      floatingActionButton: screen == WorkspaceScreen.today
          ? ValueListenableBuilder(
              valueListenable: _floatingAction,
              builder: (_, button, _) => button ?? const SizedBox.shrink(),
            )
          : null,
      body: SafeArea(
        bottom: !phone || backPath != null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showDrawer)
              SelectionArea(
                child: Drawer(
                  width: expandedRail ? 232 : 88,
                  shape: const RoundedRectangleBorder(),
                  elevation: 0,
                  child: _Navigation(
                    routes: routes,
                    active: screen?.workspace ?? screen,
                    includeSettings: true,
                    expanded: expandedRail,
                  ),
                ),
              ),
            Expanded(
              child: WorkspaceActionScope(
                actions: _actions,
                floatingAction: _floatingAction,
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _backToWorkspace(BuildContext context, String path) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(path);
  }
}

String _pageTitle(BuildContext context, WorkspaceScreen? screen) {
  final query = GoRouterState.of(context).uri.queryParameters;
  if (screen == WorkspaceScreen.progressDetail) {
    return progressDetailTitle(context, query);
  }
  if (screen == WorkspaceScreen.exercise && query.containsKey('id')) {
    return context.copy.exerciseEdit;
  }
  if (screen == WorkspaceScreen.libraryAssignments) {
    return context.copy.exerciseLibrary;
  }
  return screen?.label(context) ?? context.copy.identitySettings;
}

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({
    super.key,
    required this.screen,
    required this.identity,
    this.exerciseGuard,
  });

  final WorkspaceScreen screen;
  final IdentitySession identity;
  final ExerciseExitGuard? exerciseGuard;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: identity,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    if (screen == WorkspaceScreen.dictationPaper) {
      final words = GoRouterState.of(context).extra;
      return identity.actor?.isParent == true && words is List<String>
          ? DictationPaperPage(words: words)
          : Center(child: Text(context.copy.practiceSourceUnavailable));
    }
    if (screen == WorkspaceScreen.player || screen == WorkspaceScreen.tutor) {
      return KeyedSubtree(
        key: ValueKey(identity.actor),
        child: _content(context),
      );
    }
    final phone = MediaQuery.sizeOf(context).width < compactWidth;
    final inset = phone ? 14.0 : 28.0;
    final top = phone ? 16.0 : 28.0;
    return SingleChildScrollView(
      key: PageStorageKey(screen.path),
      padding: EdgeInsets.fromLTRB(inset, top, inset, 40),
      child: SelectableContent(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: switch (screen) {
                WorkspaceScreen.overview ||
                WorkspaceScreen.today ||
                WorkspaceScreen.characters ||
                WorkspaceScreen.progress ||
                WorkspaceScreen.progressDetail => 760,
                WorkspaceScreen.exercise || WorkspaceScreen.dictation => 920,
                _ => 960,
              },
            ),
            child: SizedBox(
              width: double.infinity,
              child: KeyedSubtree(
                key: ValueKey(identity.actor),
                child: _content(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    if (identity.actor == null) return const LoadingSkeleton.rows();
    if (identity.workspaceIsParent != screen.isParent) {
      return const SizedBox.shrink();
    }
    final query = GoRouterState.of(context).uri.queryParameters;
    if (screen == WorkspaceScreen.overview) {
      return FamilyProgress(
        session: identity,
        initialPeriod:
            ReportPeriod.values.asNameMap()[query['period']] ??
            ReportPeriod.today,
      );
    }
    if (screen == WorkspaceScreen.progressDetail) {
      final child = query['child'];
      final subject = query['subject'];
      if (child == null) return Text(context.copy.identityNoProfiles);
      if (query['kind'] == 'reviews' && subject != null) {
        return DueQuestionList(
          session: identity,
          child: child,
          subject: subject,
        );
      }
      return ChildProgress(
        session: identity,
        child: child,
        parent: true,
        detail: query['kind'],
        task: query['task'],
        subject: subject,
        grade: int.tryParse(query['grade'] ?? ''),
        practiceSkill: query['task']?.startsWith('skill:') == true
            ? query['title']
            : null,
        practiceDifficulty: query['difficulty'],
        period: ReportPeriod.values.asNameMap()[query['period']],
        date: query['date'],
      );
    }
    if (screen == WorkspaceScreen.libraryAssignments) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const LibrarySections(selected: WorkspaceScreen.libraryAssignments),
          ParentChildPanel(
            session: identity,
            content: (selected) => ParentTasks(
              key: ValueKey(selected.id),
              session: identity,
              child: selected.id,
            ),
          ),
        ],
      );
    }
    if (screen == WorkspaceScreen.tasks) {
      return TaskLibrary(session: identity);
    }
    if (screen == WorkspaceScreen.exercise) {
      final seed = GoRouterState.of(context).extra;
      return ExerciseAuthorPage(
        key: ValueKey((query['id'], seed)),
        session: identity,
        exitGuard: exerciseGuard!,
        exerciseId: query['id'],
        suggestedGrade: int.tryParse(query['grade'] ?? ''),
        revision: seed is RevisionSeed ? seed : null,
      );
    }
    final child = identity.actor?.childId;
    if (child == null) return const SizedBox.shrink();
    final setId = query['set'];
    final version = int.tryParse(query['version'] ?? '');
    final assignment = setId != null && version != null && version > 0
        ? (id: setId, version: version)
        : null;
    return switch (screen) {
      WorkspaceScreen.today => IdentityChildContent(
        key: ValueKey(child),
        session: identity,
        child: ChildToday(session: identity, child: child),
      ),
      WorkspaceScreen.dictation => AssignedDictationPage(
        key: ValueKey((child, query['assignment'])),
        session: identity,
        child: child,
        assignmentId: query['assignment'],
        exitGuard: exerciseGuard!,
      ),
      WorkspaceScreen.progress => ProgressOverview(
        key: ValueKey(child),
        session: identity,
        child: child,
      ),
      WorkspaceScreen.tutor => TutorChatPage(session: identity, child: child),
      WorkspaceScreen.characters => CharacterLookupPage(
        session: identity,
        child: child,
      ),
      WorkspaceScreen.player when query['english'] != null => EnglishPlayer(
        key: ValueKey((child, query['english'])),
        session: identity,
        child: child,
        assignment: query['english']!,
        practice: switch (GoRouterState.of(context).extra) {
          final TypedPractice practice => practice,
          _ => null,
        },
        exitGuard: exerciseGuard!,
        finish: () => _backToWorkspace(context, WorkspaceScreen.today.path),
      ),
      WorkspaceScreen.player when assignment == null => Text(
        context.copy.practiceSourceUnavailable,
      ),
      WorkspaceScreen.player => PracticePlayer(
        key: ValueKey((child, assignment)),
        session: identity,
        childId: child,
        deck: PracticeDeck.assigned,
        exitGuard: exerciseGuard,
        assignment: assignment,
        onFinish: () => _backToWorkspace(context, WorkspaceScreen.today.path),
      ),
      WorkspaceScreen.overview ||
      WorkspaceScreen.libraryAssignments ||
      WorkspaceScreen.progressDetail ||
      WorkspaceScreen.tasks ||
      WorkspaceScreen.exercise ||
      WorkspaceScreen.dictationPaper => const SizedBox.shrink(),
    };
  }
}

class _Navigation extends StatelessWidget {
  const _Navigation({
    required this.routes,
    required this.active,
    required this.includeSettings,
    this.bottom = false,
    this.expanded = false,
  });
  final List<WorkspaceScreen> routes;
  final WorkspaceScreen? active;
  final bool includeSettings;
  final bool bottom;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final route in routes)
        _NavItem(
          path: route.path,
          icon: route.icon,
          label: route.label(context),
          selected: route == active,
          horizontal: expanded,
        ),
      if (includeSettings)
        _NavItem(
          path: identitySettingsPath,
          icon: Icons.settings_outlined,
          label: context.copy.identitySettings,
          selected: active == null,
          horizontal: expanded,
        ),
    ];
    return Material(
      color: context.color.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: bottom
              ? Border(top: BorderSide(color: context.color.outlineVariant))
              : Border(right: BorderSide(color: context.color.outlineVariant)),
        ),
        child: bottom
            ? Row(children: [for (final item in items) Expanded(child: item)])
            : SizedBox(
                width: expanded ? 232 : 88,
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? 14 : 2,
                    vertical: 18,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (expanded)
                        const Padding(
                          padding: EdgeInsets.only(left: 8, bottom: 28),
                          child: TutorBrand(),
                        ),
                      for (final (index, item) in items.indexed) ...[
                        if (index == routes.length) const Divider(height: 28),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: item,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.path,
    required this.icon,
    required this.label,
    required this.selected,
    required this.horizontal,
  });
  final String path;
  final IconData icon;
  final String label;
  final bool selected;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? context.color.onPrimary
        : context.color.onSurfaceVariant;
    final compactLabel =
        !horizontal && MediaQuery.textScalerOf(context).scale(14) > 18;
    final glyph = ExcludeSemantics(child: Icon(icon, color: ink, size: 22));
    final text = Text(
      label,
      textAlign: horizontal ? TextAlign.start : TextAlign.center,
      maxLines: horizontal ? null : 3,
      overflow: horizontal ? null : TextOverflow.ellipsis,
      style: (horizontal ? context.type.titleMedium : context.type.labelLarge)
          ?.copyWith(
            color: selected && !horizontal ? context.color.primary : ink,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: compactLabel ? label : null,
      child: Material(
        color: selected && horizontal
            ? context.color.primary
            : Colors.transparent,
        borderRadius: BorderRadius.circular(horizontal ? 10 : 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => context.go(path),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontal ? 12 : 4,
                vertical: 8,
              ),
              child: horizontal
                  ? Row(
                      children: [
                        glyph,
                        const SizedBox(width: 12),
                        Expanded(child: text),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: selected ? context.color.primary : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: SizedBox(
                            width: 56,
                            height: 28,
                            child: Center(
                              child: compactLabel
                                  ? Tooltip(
                                      message: label,
                                      excludeFromSemantics: true,
                                      child: glyph,
                                    )
                                  : glyph,
                            ),
                          ),
                        ),
                        if (!compactLabel) ...[const SizedBox(height: 4), text],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
