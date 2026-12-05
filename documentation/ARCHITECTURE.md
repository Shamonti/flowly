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

Reminder notifications open the runner in confirmation mode. They do not auto-start routines.

## Import and Export Flow

- `BackupService.buildExportMap()` reads routines, steps, schedules, and supported media under app documents.
- `validateImport()` checks schema, sizes, field types, media extensions, base64 data, and unsafe paths before write.
- `BackupService.commitImport()` creates fresh IDs and writes new records. Existing records are not overwritten.
- On failure, `commitImport()` rolls back records and media created during that import attempt.

## Deletion Flow

`DeleteAllService` cancels reminders, clears active session state, clears routine, step, schedule, and history boxes, and deletes the app documents `media` directory. It leaves settings and the Hive encryption key intact.
