# Task 2: Encrypted Hive + secure key + repositories + models

## Requirements

1. Models (no user_id): Routine, Step, Schedule, HistoryEntry — fields per plan:
   - Routine: id, name, color/icon, createdAt, updatedAt, isTemplate
   - Step: id, routineId, order, title, durationSecs, notes, audioPath?, imagePath?
   - Schedule: id, routineId, timeOfDay, repeatPattern, active
   - HistoryEntry: id, routineId, startedAt, endedAt, stepsCompleted, totalTimeSecs, detailJson?
2. Hive boxes: `routines`, `steps`, `schedules`, `history`, `meta` (schema version).
3. AES encryption for Hive; generate key once; store ONLY in flutter_secure_storage; never log key.
4. Adapters + encryption bootstrap in `lib/data/local/`.
5. Repositories with clear interfaces in `lib/data/repositories/`.
6. Schema version migrate stub in meta box.
7. Wire bootstrap from app start (after ProviderScope) without crashing on empty store.
8. Unit tests for repositories (in-memory/fake where secure storage hard) and model (de)serialization.

## Out of scope

UI CRUD, runner, schedules UI, import/export UI.

## Constraints

- NEVER git commit.
- Minimal; follow existing folder layout.
- No secrets in source; no plaintext Hive key in SharedPreferences.
