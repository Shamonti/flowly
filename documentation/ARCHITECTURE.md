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
    Android[Android foreground service, notifications, WorkManager]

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
- **Runner** (`RunnerScreen`): a large ring for the current step's countdown, the step title, a "Next up" line, stat tiles (step, routine time left, elapsed time), and Skip and Pause/Resume pill buttons.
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
    User->>RunnerScreen: Pause, Resume, or Next
    RunnerScreen->>SessionController: pause/resume/skip
    SessionController->>SessionRepo: save active state
    SessionController->>HistoryRepo: save completion
    SessionController->>SessionRepo: clear active session
    RunnerScreen->>ForegroundService: stop notification
```

Timer state uses `stepEndsAt` epoch milliseconds. The app does not rely on counting ticks, so missed ticks after backgrounding, screen-off, or process restore reconcile against wall-clock time.

**Short version (busy days).** Each step has a `skipInShort` flag (`RoutineStep` Hive field 9; defaults to `false`). "Start short version…" in the routine card's menu (shown when the routine has two or more steps) opens a bottom sheet with a checkbox for each step. Steps without the flag start ticked, and the footer shows the run's length and end time. Start passes the ticked ids as `onlyStepIds` to `RunnerScreen`, which keeps only those steps before `start()`. The selection is for that run only and is never saved. The session stores the steps it actually runs, so restore and history need no extra state. Reminders always start the full routine.

**Owner routines seed.** `seedOwnerRoutines()` (`lib/services/owner_routines_seed.dart`) runs in `main.dart` before `ReminderScheduler.rescheduleAll`. It adds the Morning Routine (10 steps, daily 07:10) and the Night Ritual (17 steps, daily 20:00) from `docs/reference/routinery-screenshots/`. It runs once, guarded by the meta flag `seed.ownerRoutinesV1`, and skips a routine whose name already exists. Delete-all keeps settings, so the seed does not come back after it.

**Estimated end time.** Computed, never stored. The routine card shows now + the total duration. The runner shows "Ends at" as now + the time left in the routine, so the estimate moves later while paused or in overtime. Both use `TimeOfDay.format`, which follows the device's 12h/24h setting.

## Reminder Flow

```mermaid
sequenceDiagram
    participant Editor
    participant ReminderScheduler
    participant WorkManager
    participant Notification
    participant App

    Editor->>ReminderScheduler: rescheduleRoutine()
    ReminderScheduler->>WorkManager: register one-off reminder task
    WorkManager->>ReminderScheduler: execute callback at due time
    ReminderScheduler->>Notification: show local reminder
    Notification->>App: launch with routineId payload
    App->>RunnerScreen: open routine start prompt
```

Reminder notifications open the runner in confirmation mode. They do not auto-start routines. Their status-bar icon is `@drawable/ic_stat_flowly`, a white vector; `res/raw/keep.xml` stops release shrinking from removing it. The launcher icon is an adaptive icon (`mipmap-anydpi-v26/ic_launcher.xml`) with a monochrome layer. The legacy PNG mipmaps for API < 26 are still the Flutter default.

## Import and Export Flow

- `BackupService.buildExportMap()` reads routines, steps, schedules, and supported media under app documents.
- `validateImport()` checks schema, sizes, field types, media extensions, base64 data, and unsafe paths before write. Step `skipInShort` is optional (older backups lack it); a non-bool value is rejected.
- `BackupService.commitImport()` creates fresh IDs and writes new records. Existing records are not overwritten.
- On failure, `commitImport()` rolls back records and media created during that import attempt.

## Uninstall Survival (Android Auto Backup)

- **Write:** `FlowlyApp` calls `BackupService.writeSnapshot()` from an `AppLifecycleListener.onHide`. It writes the export JSON to `<files>/backup/flowly-routines.json` via a `.tmp` file and a rename. If the JSON exceeds 2MB it is rebuilt without media.
- **Back up:** Android backs up that file to the user's Google account, typically about once a day while the phone is idle, charging and on Wi-Fi. The backup rules include nothing else. Hive files can't be restored because their key is in Keystore.
- **Restore:** after a reinstall with the same Google account and applicationId, Android puts the file back before first launch. `main()` calls `restoreSnapshotIfEmpty()` after Hive init and **before** `seedOwnerRoutines()`. The seed then skips the restored routines by name, and `rescheduleAll` registers their reminders.
- Run history and settings are not backed up.

## Deletion Flow

`DeleteAllService` cancels reminders, clears active session state, clears routine, step, schedule, and history boxes, and deletes the app documents `media` directory. It leaves settings and the Hive encryption key intact.
