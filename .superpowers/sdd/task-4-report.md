# Task 4 report: Wall-clock session runner

## Status: Done

## Commits
None (per mandate). All changes are uncommitted working-tree edits/additions.

## What was built
- `RunnerSession`/`RunnerStep` models (`lib/features/runner/runner_models.dart`): wall-clock anchored, `stepEndsAtMs` epoch-ms is the only source of truth for remaining time; `remainingSecsAt(now)` always derives from it.
- `SessionController` (Riverpod `Notifier`, `lib/features/runner/session_controller.dart`): start/pause/resume/skip/markDone/reset/tick, plus kill-and-restore reconciliation in `build()` that fast-forwards through any steps whose end time already passed while the process was dead, or marks the session completed if the whole routine elapsed.
- `SessionRepository` (`lib/data/repositories/session_repository.dart`): JSON-encodes the active session into the existing encrypted Hive `meta` box (one key, `activeSession`); cleared on reset/complete.
- `RunnerScreen` (`lib/features/runner/runner_screen.dart`): dominant mm:ss digits, Pause/Resume + Next buttons (inherit the app's existing 48dp min-size button theme), break-step label, exit confirmation, 1s UI ticker that calls `controller.tick()` (never decrements its own counter).
- Foreground service (`lib/services/runner_foreground_service.dart`, `runner_task_handler.dart`, `runner_notification_actions.dart`): `flutter_foreground_task` + namespaced action IDs (`flowly.runner.*`); Pause/Skip/Open notification buttons relay to the UI isolate via `sendDataToMain`; all calls gated behind `Platform.isAndroid` so desktop/tests never touch the plugin channel.
- Wired a Start (play icon) button on each routine card to `RunnerScreen`; added `isBreak` flag to `RoutineStep` (default `false`, backward-compatible Hive field 8) so a step can opt into "break" styling in the runner.
- `AndroidManifest.xml`: declared `FOREGROUND_SERVICE_SPECIAL_USE` + the service with `foregroundServiceType="specialUse"` and a `PROPERTY_SPECIAL_USE_FGS_SUBTYPE` description (chosen over `dataSync` since this app does no network sync). `FOREGROUND_SERVICE`/`WAKE_LOCK`/`POST_NOTIFICATIONS` come from the plugin's own manifest merge, not duplicated.

## Tests
- `flutter test`: 20/20 passing (9 new unit tests in `session_controller_test.dart`: start, tick-before/after-end, skip-to-completion, pause/resume with a frozen remainder, reset, and 3 restore scenarios with a fake clock jumped forward across one/many/all steps; 2 new widget tests in `runner_screen_test.dart`: Pause+Next shown at ≥48dp, Skip advances the displayed title). Pre-existing 9 tests still pass.
- `flutter analyze`: 0 issues.
- Could not build/run on an actual device (no Android SDK in this environment), so native manifest merge and the foreground-service notification itself are unverified end-to-end; verified by reading the plugin's native source instead (see concerns).

## Security self-review
- Verified in `flutter_foreground_task` 11.0.3 native source: content intent, dismiss intent, and notification-button intents all set `PendingIntent.FLAG_IMMUTABLE`.
- Action IDs are namespaced (`flowly.runner.pause/resume/skip/open`), can't collide with other notifications.
- Notification channel is LOW importance, `onlyAlertOnce`, no sound/vibration: minimal interruption for a persistent progress notification.
- Runtime `POST_NOTIFICATIONS` request is preceded by a plain-language rationale dialog, only shown if not already granted.
- Session state persists inside the existing AES-encrypted Hive box; no new plaintext storage.
- Service is `exported="false"`; no new exported surface.

## Concerns
- Notification `visibility` defaults to `VISIBILITY_PUBLIC`, so the current step's title is readable on the lock screen; acceptable for a personal routine app but worth revisiting if step titles could hold sensitive text.
- `specialUse` foreground service type is the most honest fit available (no "timer" type exists), but Play Store review may still ask for justification if this ever ships there.
- End-to-end device behavior (actual notification rendering, button taps, boot survival) is unverified since no Android SDK/emulator was available here.
- History recording on session completion was intentionally left out (out of scope: "history UI"); the controller clears the session on completion without writing a `HistoryEntry`.

Report: `.superpowers/sdd/task-4-report.md`

## Fix pass: Critical 1, Critical 2, Important, Minor

### Critical 1 — Wall-clock catch-up on wake/tick

`SessionController.tick()` only called `_advance()`, which steps forward exactly one index no matter how far wall-clock time had actually moved. A device sleep/throttle spanning two or more step durations between ticks would advance only one step and re-anchor `stepEndsAtMs` to `now + nextStep.duration`, silently discarding the overdue remainder, instead of landing on the step the wall clock says should be current (the same bug `_reconcile()` already fixed for kill/restore, just not for the live tick path).

Fix (`lib/features/runner/session_controller.dart`): `tick()` now calls the same `_reconcile(session, now)` used by `build()`'s restore path instead of `_advance()`. `_reconcile` loops forward through every step whose end time has already passed, so one missed/delayed tick that spans N overdue steps still lands on the correct step with the correct remaining time, or completes the session if the whole routine elapsed. `_advance()` is kept as-is for `skip()`/`markDone()`, which are explicit single-step user actions, not wall-clock catch-up.

### Critical 2 — Kill restore must reopen runner + bind FG notification

Two gaps:
1. `FlowlyApp` always set `home: RoutineListScreen()`; a stored `activeSession` (running/paused) was never routed back into `RunnerScreen` on a cold start after the process was killed.
2. `RunnerScreen._ensureSessionStarted()` recognized a restored/matching session and correctly skipped calling `start()` again, but `_syncForegroundService` was only wired through `ref.listen`, which fires on *changes* after the listener is registered. A restored session that doesn't change state never produces a change event, so the foreground notification was never (re)bound for it.

Fix:
- `lib/app.dart`: `FlowlyApp.home` is now `_StartupScreen`, which watches `sessionControllerProvider`. If there's an active (non-completed) session, it looks up the owning routine and renders `RunnerScreen` directly for it; otherwise it renders `RoutineListScreen` as before. If the stored session points at a routine that's since been deleted, it resets the orphaned session and falls back to the list.
- `lib/features/runner/runner_screen.dart`: when `_ensureSessionStarted()` finds a matching, already-active session (the restore case), it now explicitly calls `_syncForegroundService(null, existing)` before returning, so the FG notification/service is bound/updated for the restored state even though no `start()`-driven state change ever fires `ref.listen`.

### Important — Pause/Skip when main isolate dead

`_RunnerTaskHandler.onNotificationButtonPressed` only called `FlutterForegroundTask.sendDataToMain(id)`. If the main (UI) isolate/process was dead, that's a no-op (no live port registered), so a Pause/Skip tap on the notification silently did nothing while the process was dead, and was lost forever (not just delayed).

Picked the simplest working approach from the brief's options: persist the action using `flutter_foreground_task`'s own `saveData`/`getData`/`removeData` (`lib/services/...`), which are backed by native `SharedPreferences` and are therefore readable from both isolates and durable across the main isolate's death, without touching the app's encrypted Hive bootstrap from the background isolate (which would need its own key-loading/encryption setup there).

- `lib/services/runner_notification_actions.dart`: added a namespaced `pendingActionKey` constant shared by both isolates.
- `lib/services/runner_task_handler.dart`: `onNotificationButtonPressed` now also writes the pressed action id to that key via `FlutterForegroundTask.saveData` (for pause/resume/skip; `open` just launches the app as before).
- `lib/services/runner_foreground_service.dart`: added `consumePendingAction()` (read + clear) and `clearPendingAction()`.
- `lib/features/runner/runner_screen.dart`: on every attach (`initState`'s first-frame callback, which already runs on cold start via the Critical 2 fix and on every normal screen open), reads and consumes any pending action and applies it via a new shared `_applyAction` helper. When an action *is* delivered live through `sendDataToMain` (`_onTaskData`), it also clears any stale pending flag first, so a live-delivered action never gets replayed on a later restart.

This is gated behind the existing `_isAndroid` check, so desktop/tests never touch the `shared_preferences`-backed plugin channel.

Known limit: there's a small window between the task handler writing the pending action and the main isolate's own live handling of the same button press (if main happens to still be alive) where both could run; worst case is a harmless duplicate pause (no-op if already paused) or an extra skip. `shortcut: no mutex between the live sendDataToMain path and the durable-write path, acceptable because notification taps are low-frequency human actions; upgrade to a sequence-numbered/acked action if this ever needs to be exact.`

### Minor — Preserve `isBreak` through editor save

`RoutineEditorScreen._save()` built each `RoutineStep` without passing `isBreak`, so every save (including editing an existing step with `isBreak: true`) silently reset it to `false`. `_StepDraft` didn't carry the field at all, and the step-edit dialog's Save handler built a fresh draft without it either.

Fix (`lib/features/routines/routine_list_screen.dart`): added `isBreak` to `_StepDraft` (default `false`), threaded it through `_StepDraft.fromStep`, the dialog's Save handler (`widget.step?.isBreak ?? false`), and `_save()`'s `RoutineStep(...)` construction. No new UI toggle was added (out of scope per "tiny" guidance); this only stops the existing value from being lost on save.

### Tests

Added:
- `test/widget_test.dart`: `a running session on disk reopens the runner on startup` — seeds a paused `RunnerSession` in a fake `SessionRepository`, pumps `FlowlyApp`, and asserts it lands on the runner (step title + Resume button visible) instead of the routine list. Required adding a `sessionRepositoryProvider` override (`_FakeSessionRepository`) to `pumpFlowly()`, since `FlowlyApp` now reads that provider on startup.

No new test was added for the Important fix's isolate-dead path: it needs a real `shared_preferences` platform channel round-trip across two isolates, which isn't exercisable from `flutter_test`'s single-isolate widget tests. Verified by code reading instead (see Concerns).

Commands run:

```
flutter analyze
# No issues found!

flutter test
# All tests passed! (20/20)

flutter test -r expanded --concurrency=1
# All tests passed! (20/20) — re-run with a deterministic single-worker,
# expanded reporter to double check the default compact reporter's output
# (which showed some confusingly repeated per-file lines under concurrent
# shards) wasn't hiding a failure. It wasn't: same 20/20, same test names.
```

### Concerns carried forward
- The Important fix's durable pending-action path is unverified end-to-end on a real device/emulator (none available here), same constraint as the original build. Verified by reading `flutter_foreground_task`'s `saveData`/`getData` source (confirmed `SharedPreferences`-backed, isolate-agnostic) instead.
- `_StartupScreen`'s orphaned-session fallback (routine deleted while a session was active) is reachable but has no dedicated test; covered only by code reading.
- No toggle exists anywhere in the UI to actually set `isBreak: true` on a step; the Minor fix only stops an existing `true` value (however it got set) from being lost on edit/save.

## Fix pass: Important race in pending notification actions

`_RunnerTaskHandler.onNotificationButtonPressed` previously sent the live action to the main isolate before the durable `saveData` write completed. If the main isolate handled that live message and called `clearPendingAction()` first, the later save could recreate the pending action and replay it on next attach.

Fix (`lib/services/runner_task_handler.dart`): pause/resume/skip actions now call `saveRunnerPendingActionThenSend()`, which awaits the pending-action write before delivering the live message. The `finally` still sends the live message if storage throws, preserving the existing live behavior rather than dropping a tap.

Test added (`test/services/runner_task_handler_test.dart`): verifies the save future completes before `sendDataToMain` fires, using injected callbacks so the race order is deterministic and does not need a platform channel.

Commands run:

```
flutter test test/services/runner_task_handler_test.dart test/features/runner/runner_screen_test.dart
# All tests passed! (3/3)

flutter analyze
# No issues found!
```

Lints: IDE diagnostics clean for `runner_task_handler.dart` and `runner_task_handler_test.dart`.
