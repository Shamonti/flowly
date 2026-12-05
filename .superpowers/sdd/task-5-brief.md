# Task 5: Schedules via WorkManager + history/streaks

## Requirements

1. Schedule CRUD UI (timeOfDay, repeatPattern, active) wired to repository.
2. WorkManager registration via `workmanager` + `flutter_local_notifications`.
3. Reminder notification opens runner; does NOT auto-start until user confirms.
4. After reboot: reschedule from schedules box on plugin callback.
5. History: write HistoryEntry on session complete; list + simple streak/total time helpers.
6. Unit tests: schedule next-fire calculation; history streak helper.

## Out of scope

Import/export, docs overhaul (task 7).

## Constraints

- NEVER git commit.
- Exact alarm best-effort; document if SCHEDULE_EXACT_ALARM needed.
