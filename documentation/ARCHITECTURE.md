# Flowly Architecture

## Product Shape

Flowly MVP is an Android-only, local-first Flutter app. It stores routines, steps, reminders, history, settings, and active session state on device. No backend, account, cloud sync, analytics, or purchase layer ships in the MVP.

## Layers

```mermaid
flowchart TB
    UI[Flutter screens and widgets]
    State[Riverpod providers and controllers]
    Repos[Repository interfaces]
    Services[Platform and domain services]
    Hive[Encrypted Hive boxes]
    Android[Android foreground service, notifications, exact alarms]

    UI --> State
    State --> Repos
    State --> Services
    Repos --> Hive
    Services --> Hive
    Services --> Android
```

## Key Boxes and Repositories

- `FlowlyBoxes` owns Hive boxes for routines, steps, schedules, history, and meta.
- `HiveBootstrap` registers adapters, reads or creates the AES key, opens encrypted boxes, and records schema version.
- `RoutineRepository`, `StepRepository`, `ScheduleRepository`, `HistoryRepository`, `SessionRepository`, and `SettingsRepository` isolate the UI from Hive details.
- `flowlyBoxesProvider` is the root dependency override used by `main.dart`, tests, and integration tests.

## UI and Visual Design

The look follows a soft, raised "calm dashboard" style: a cool gray canvas, floating rounded cards with diffuse shadows, a periwinkle-blue accent (`#5B7CFA`), and pill-shaped buttons.

- `lib/core/theme/app_theme.dart` holds every color, radius (24 for cards), shadow, button, and input style. Light and dark themes share one builder. Screens style through the theme, not with one-off colors.
- `lib/core/widgets/soft_widgets.dart` holds the two shared pieces: `ProgressRing` (a rounded-cap circular progress with a centered child) and `StatTile` (tinted icon chip, bold value, muted label).
- **Home** (`RoutineListScreen`): greeting header with a Settings button, a Today card (routines finished today out of all routines, with a ring), stat tiles (Focus total, Streak, Runs done), an All/To do/Done filter (no search or sort), routine cards (tap to edit, a play button to start, a menu for short version, edit and delete), and a floating bottom bar: Home, History, a raised create button, Today, and Settings.
- **Today** (`TodayScreen`, in `routine_list_screen.dart`): active schedules that fire today (`scheduleFiresOn` in `schedule_calculator.dart`), sorted by time, each with its start–end window (start + step total), a done tick or "Starts in / Now / Missed", and a play button. Routines with no reminder today are listed under "Anytime". It reads `activeSchedulesProvider`, which the editor and delete flows invalidate.
- **Runner** (`RunnerScreen`): a large ring for the current step's countdown, a "− 5m +" chip (or "Notify again" in overtime), the step title, a "Next up" line, stat tiles (step, routine time left, elapsed time), "Ends at" with a Rearrange button, and Pause/Resume | Done | Skip pill buttons.
- **History** (`HistoryScreen`): the same stat tiles above a card per completed run.

Home reads `historyEntriesProvider` for its Today card and stats. The provider is refreshed when a runner opened from home or from a reminder closes, and after import or delete-all.

## Runner Flow

```mermaid
sequenceDiagram
    participant User
    participant RunnerScreen
    participant SessionController
    participant SessionRepo
    participant HistoryRepo
    participant ForegroundService

    User->>RunnerScreen: Start routine
    RunnerScreen->>SessionController: start(routineId, steps)
    SessionController->>SessionRepo: save active session
    RunnerScreen->>ForegroundService: start/update notification
    RunnerScreen->>SessionController: tick each second
    SessionController->>SessionController: reconcile wall-clock stepEndsAt
    User->>RunnerScreen: Pause, Resume, Done, Skip, ±1 min, Rearrange, Move to end
    RunnerScreen->>SessionController: pause/resume/markDone/skip/adjustTime/rearrange/moveCurrentToEnd
    SessionController->>SessionRepo: save active state
    SessionController->>HistoryRepo: save completion
    SessionController->>SessionRepo: clear active session
    RunnerScreen->>ForegroundService: stop notification
```

Timer state uses `stepEndsAt` epoch milliseconds. The app does not rely on counting ticks, so missed ticks after backgrounding, screen-off, or process restore reconcile against wall-clock time.

**Auto-next and overtime (per step).** Each step has an `autoNext` flag (`RoutineStep` Hive field 10, backup key `autoNext`; defaults to `false`). Off, which is the default and matches Routinery, means that when a step's time runs out the timer keeps counting up in red (`+02:34`, "Time's up") until the user taps Done. On means the next step starts by itself. The routine-level "Auto-advance steps" switch (`Routine` Hive field 7) was removed. Old records and backups that still carry it read fine and it is ignored, so every existing step now counts up. `RunnerStep` copies the flag into the session. Wall-clock reconcile (ticks and kill/restore) fast-forwards only through steps with Auto-next and stops at the first one without it, which then waits in overtime. Pausing stores a signed `remainingSecs` (negative = overtime), so resume keeps counting from the same overtime and the recorded `secs` include it.

**Time's-up alert and overtime nudges.** The runner's 1 s ticker fires the in-app alert when the step reaches zero (`overtimeMark` 0) and at each later mark while the UI is alive. The alert key is run start, step index, duration and mark. Paused runs never fire it, and Done or Skip ends it because the index changes. Each alert does three things:
- speaks "<step>, time's up" through `VoiceGuide.timeUp` (silent when the voice is muted);
- changes the timer notification text to "<step> · time's up" (that channel is `onlyAlertOnce`, so it doesn't sound);
- posts a heads-up nudge through `ReminderScheduler.showNudge` on the `flowly_reminders` channel. The nudge is posted only at mark 0. It uses one fixed id and times out after 4 min.

Later heads-ups are scheduled, not ticker-driven. `_syncNudges` in the runner calls `ReminderScheduler.scheduleOvertimeNudges` with `kOvertimeMarksSecs` (+1, +5 and +10 min). These are exact alarms (`zonedSchedule`, ids nudge id + 1..3, marks already past are skipped, 4 min timeout each), so they fire with the screen off or the process dead. Nothing is posted after +10 min.
- Cancelled (`cancelNudge`, all four ids) on pause, Done and skip, including from the notification buttons while the UI is dead (`runner_task_handler.dart`), and on end session, completion and delete-all.
- Rescheduled on resume, on the ± time chip, and for a restored session (`_ensureSessionStarted`).
- Limit: Pause then Resume from the notification with the UI dead does not reschedule the nudges until the UI runs.

The "Notify again" chip repeats the in-app alert only.

**Rain sounds.** `NoisePlayer` (`lib/services/noise_player.dart`) loops the bundled `assets/audio/rain.ogg` with `ReleaseMode.loop`.
- There is one app-wide instance (`noisePlayerProvider`), driven from `FlowlyApp`.
- `FlowlyApp` listens to the session and to the `settings.backgroundNoise` flag. It plays while the setting is on and a run is in progress, pauses otherwise, and stops when the run ends or is cleared.
- Commands run in order through a `Future` chain, so a quick pause/resume burst always ends in the last state. The source is loaded once and later starts use `resume()`.
- History: the earlier per-`RunnerScreen` brown-noise player got stuck. Two runner screens can be alive at once (pushed plus the startup screen), and the startup screen also remounted on every session change. Each new screen took over audio, so pause and stop went to a player that had never played.
- `_StartupScreen` now rebuilds only when the active routine id changes.

**In-run edits.** `adjustTime(±60)` changes the current step's duration and end time by the same amount, so the ring, "Ends at" and the recorded time stay consistent; shortening stops at zero time left. `rearrange(ids)` reorders only the steps after the current one, for this run only. Both are saved with the session, so they survive restore.

**Move to end.** The runner's "More" menu has "Move to end" (hidden on the last step). `SessionController.moveCurrentToEnd()` removes the current step, appends it, and starts the next step. It records no result, works while paused, and is a no-op on the last step or a completed run. When the moved step comes up again it runs with its full duration.

**Timer notification.** Buttons: Pause/Resume, Done, Skip. Android shows at most three, and tapping the notification body opens the app. All of them go through `saveRunnerPendingActionThenSend`, so a tap while the app process is dead is applied when it reattaches.

**Short version (busy days).** Each step has a `skipInShort` flag (`RoutineStep` Hive field 9; defaults to `false`). "Start short version…" in the routine card's menu (shown when the routine has two or more steps) opens a bottom sheet with a checkbox for each step. Steps without the flag start ticked, and the footer shows the run's length and end time. Start passes the ticked ids as `onlyStepIds` to `RunnerScreen`, which keeps only those steps before `start()`. The selection is for that run only and is never saved. The session stores the steps it actually runs, so restore and history need no extra state. Reminders always start the full routine.

**Owner routines seed.** `seedOwnerRoutines()` (`lib/services/owner_routines_seed.dart`) runs in `main.dart` before `ReminderScheduler.rescheduleAll`. It adds the Morning Routine (10 steps, daily 07:10) and the Night Ritual (17 steps, daily 20:00) from `docs/reference/routinery-screenshots/`. It runs once, guarded by the meta flag `seed.ownerRoutinesV1`, and skips a routine whose name already exists. Delete-all keeps settings, so the seed does not come back after it.

**Estimated end time.** Computed, never stored. The routine card shows now + the total duration. The runner shows "Ends at" as now + the time left in the routine, so the estimate moves later while paused or in overtime. Both use `TimeOfDay.format`, which follows the device's 12h/24h setting.

## Reminder Flow

```mermaid
sequenceDiagram
    participant Editor
    participant ReminderScheduler
    participant AlarmManager
    participant Notification
    participant App

    Editor->>ReminderScheduler: rescheduleRoutine()
    ReminderScheduler->>AlarmManager: zonedSchedule (exact, allow while idle)
    AlarmManager->>Notification: show local reminder at due time
    Notification->>App: launch with routineId payload
    App->>RunnerScreen: open routine start prompt
```

Reminders use `flutter_local_notifications` `zonedSchedule` with `exactAllowWhileIdle`, so they fire on time in Doze. If Android refuses exact scheduling (`PlatformException`, for example a revoked permission on API 31/32), the same call is retried as `inexactAllowWhileIdle`. `workmanager` was removed. Daily schedules make one notification that repeats by time of day. Other patterns (weekdays, weekends, custom `days:`) make one notification per chosen weekday, so a custom `days:` pattern fires only on those days. Notification ids are stable: `scheduleNotificationId` is an FNV-1a hash of the schedule id with 8 slots per schedule (slot = weekday), and `cancel` clears all 8. `main()` calls `rescheduleAll` at launch, and the plugin's boot receiver re-arms alarms after a reboot. The manifest declares `USE_EXACT_ALARM`, `SCHEDULE_EXACT_ALARM` (`maxSdkVersion` 32), `RECEIVE_BOOT_COMPLETED` and the plugin's boot receivers.

Shortcut: fire times are anchored to UTC, so after a DST change or a time-zone change they can drift by an hour until the next `rescheduleAll`. `USE_EXACT_ALARM` is restricted by Play policy to alarm and calendar style apps, which needs review before a Play release.

Reminder notifications open the runner in confirmation mode. They do not auto-start routines. Their status-bar icon is `@drawable/ic_stat_flowly`, a white vector; `res/raw/keep.xml` stops release shrinking from removing it. The launcher icon is an adaptive icon (`mipmap-anydpi-v26/ic_launcher.xml`) with a monochrome layer. The legacy PNG mipmaps for API < 26 are still the Flutter default.

## Import and Export Flow

- `BackupService.buildExportMap()` reads routines, steps, schedules, and supported media under app documents. It also writes a top-level `history` list (newest first, capped at 10 000): each run stores `routine` (index into `routines`, or null if that routine was deleted), `startedAt`, `endedAt`, `stepsCompleted`, `totalTimeSecs` and `detailJson`. Runs the validator would reject are skipped, and a `detailJson` over 20 000 chars is written as null.
- `validateImport()` checks schema, sizes, field types, media extensions, base64 data, and unsafe paths before write. Step `skipInShort` and `autoNext` are optional (older backups lack them); a non-bool value is rejected. A routine-level `autoNext` key from older backups is ignored.
- `BackupService.commitImport()` creates fresh IDs and writes new records. Existing records are not overwritten. History is committed only with `includeHistory: true`, which only the snapshot restore passes; a null routine index becomes the placeholder id `'deleted-routine'`. The manual Settings import ignores history.
- On failure, `commitImport()` rolls back records and media created during that import attempt.

## Uninstall Survival (Android Auto Backup)

- **Write:** `FlowlyApp` calls `BackupService.writeSnapshot()` from an `AppLifecycleListener.onHide`. It writes the export JSON to `<files>/backup/flowly-routines.json` via a `.tmp` file and a rename. If the JSON exceeds 2MB it is rebuilt without media, then without history `detailJson`, then with the oldest history halved until it fits.
- **Back up:** Android backs up that file to the user's Google account, typically about once a day while the phone is idle, charging and on Wi-Fi. The backup rules include nothing else. Hive files can't be restored because their key is in Keystore.
- **Restore:** after a reinstall with the same Google account and applicationId, Android puts the file back before first launch. `main()` calls `restoreSnapshotIfEmpty()` (skipped when routines **or** history already exist) after Hive init and **before** `seedOwnerRoutines()`. The seed then skips the restored routines by name, and `rescheduleAll` registers their reminders.
- Run history is in the snapshot, so streaks and stats survive a reinstall. Settings are not backed up. If all routines are deleted but history is kept, a later reinstall restores only once.

## Deletion Flow

`DeleteAllService` cancels reminders, clears active session state, clears routine, step, schedule, and history boxes, and deletes the app documents `media` directory. It leaves settings and the Hive encryption key intact.
