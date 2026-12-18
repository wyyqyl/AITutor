import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

enum WorkspaceScreen {
  overview('/progress', Icons.insights_outlined, isParent: true),
  tasks('/library', Icons.folder_outlined, isParent: true),
  progressDetail(
    '/progress/detail',
    Icons.query_stats,
    isParent: true,
    workspace: overview,
  ),
  libraryAssignments(
    '/library/assignments',
    Icons.assignment_outlined,
    isParent: true,
    workspace: tasks,
  ),
  today('/today', Icons.today_outlined),
  tutor('/tutor', Icons.school_outlined),
  characters('/characters', Icons.translate),
  exercise(
    '/library/exercise',
    Icons.edit_outlined,
    isParent: true,
    workspace: tasks,
  ),
  dictationPaper(
    '/library/paper',
    Icons.print_outlined,
    isParent: true,
    workspace: tasks,
  ),
  dictation('/today/dictation', Icons.hearing_outlined, workspace: today),
  player('/today/practice', Icons.edit_note_outlined, workspace: today),
  progress('/today/progress', Icons.insights_outlined, workspace: today);

  const WorkspaceScreen(
    this.path,
    this.icon, {
    this.isParent = false,
    this.workspace,
  });
  final String path;
  final IconData icon;
  final bool isParent;
  final WorkspaceScreen? workspace;

  bool get isDetail => workspace != null;

  static Iterable<WorkspaceScreen> get workspaces =>
      values.where((screen) => !screen.isDetail);

  static WorkspaceScreen? forPath(String path) {
    for (final screen in values) {
      if (screen.path == path) return screen;
    }
    return null;
  }

  String label(BuildContext context) => switch (this) {
    overview => context.copy.exerciseProgress,
    progressDetail => context.copy.exerciseProgress,
    libraryAssignments => context.copy.libraryAssignments,
    tasks => context.copy.exerciseLibrary,
    exercise => context.copy.exerciseCreate,
    dictationPaper => context.copy.dictationPaper,
    dictation => context.copy.dictation,
    today => context.copy.today,
    progress => context.copy.myProgress,
    player => context.copy.practice,
    tutor => context.copy.tutor,
    characters => context.copy.charactersTab,
  };
}
