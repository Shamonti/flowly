/// Namespaced IDs for the runner notification's action buttons, so they
/// can't collide with action IDs from any other feature/notification.
class RunnerNotificationActions {
  RunnerNotificationActions._();

  static const pause = 'flowly.runner.pause';
  static const resume = 'flowly.runner.resume';
  static const skip = 'flowly.runner.skip';
  static const done = 'flowly.runner.done';
  static const open = 'flowly.runner.open';

  /// Storage key for a pause/resume/skip/done action pressed while the main
  /// isolate was dead (so [FlutterForegroundTask.sendDataToMain] had no
  /// live port to deliver to). Backed by `flutter_foreground_task`'s own
  /// `saveData`/`getData`, which use native SharedPreferences and so are
  /// readable from either isolate and survive the main isolate's death.
  static const pendingActionKey = 'flowly.runner.pendingAction';
}
