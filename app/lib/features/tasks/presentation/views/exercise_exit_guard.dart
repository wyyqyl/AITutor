class ExerciseExitGuard {
  Future<bool> Function()? confirm;

  Future<bool> mayExit() async => await confirm?.call() ?? true;
}
