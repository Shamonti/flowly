# Task 4: Wall-clock session runner + foreground service + notif actions + restore

## Requirements

1. Session controller: start / pause / resume / skip / reset / mark done / auto-advance.
2. Wall-clock: persist `stepEndsAt` epoch ms; recompute remaining on resume/isolate wake. Never trust 1s tick alone.
3. Optional break step mid-run.
4. Runner UI: dominant timer digits; Pause/Next ≥48dp.
5. Foreground service via `flutter_foreground_task` + persistent notification while timer runs.
6. Notification actions: Pause / Skip / Open. PendingIntent immutable; action IDs namespaced.
7. Session restore: if killed mid-run, reopen to active step with correct remaining + FG notif bound.
8. Keep FG service on pause; stop on Reset/complete/user exit session.
9. Unit tests: advance, skip, pause/resume, wall-clock remaining after fake clock jump.
10. Widget test: Pause/Next shown; Skip advances title.

## Android

Declare only needed Android 13+/14 permissions; runtime request with plain rationale when required.

## Out of scope

Schedules CRUD/WorkManager, history UI, import/export.

## Constraints

- NEVER git commit.
- Minimal. No cloud.
