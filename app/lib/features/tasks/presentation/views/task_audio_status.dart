import 'package:ai_tutor/core/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/task_models.dart';

String taskAudioStatus(BuildContext context, HouseholdTask task) {
  final c = context.copy;
  if (!task.reviewed) return c.exerciseAudioOnSave;
  if (task.audioReady == task.audioTotal) return c.exerciseAudioReady;
  if (task.audioIssues.isNotEmpty) {
    return c.exerciseAudioFailed(task.audioReady, task.audioTotal);
  }
  return c.exerciseAudioDownloading(task.audioReady, task.audioTotal);
}
