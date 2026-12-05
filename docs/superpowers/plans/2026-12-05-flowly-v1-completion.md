# Flowly v1 Completion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Load the project skill `flowly-flutter` (`.claude/skills/flowly-flutter/SKILL.md`) before running any Flutter command.

**Goal:** Close the gaps between the shipped MVP (SDD tasks 1–7 + security fixes, 45/45 tests) and the SRS, then make the app release-ready on Android.

**Architecture:** No new layers. Each feature extends an existing unit: `SessionController` / `RunnerStep` for runner behavior, `_StepDialog` in `routine_list_screen.dart` for editing, `history_stats.dart` for analytics, `BackupService` for share/media. One new service (`MediaStore`) owns writing files into the sandboxed `media/` directory, and one (`VoiceGuide`) wraps text-to-speech.

**Tech Stack:** Flutter (SDK at `/d/PROJECTS/tools/flutter/bin`), Dart ^3.13.7, Riverpod 3, encrypted Hive, file_picker, share_plus, flutter_foreground_task. One new dependency, `flutter_tts` (Task 5 only).

**Spec:** `documentation/deep-research-report.md` (SRS), `documentation/ARCHITECTURE.md`, `documentation/SECURITY.md`, `.impeccable/critique/2026-11-04T10-16-03Z__eatures-routines-routine-list-screen-dart-91da6123.md`

## Already Done (do not redo)

The SDD ledger (`.superpowers/sdd/progress.md`) and the code show these are in place: list card with Start as the primary action and Delete in an overflow menu, a step progress bar, a "Next up" label, a distinct paused state, "Skip step"/"Finish" labels, history showing routine names, a streak tile, export/import with rollback, delete-all, and a media path sandbox.

## Global Constraints

- **NEVER commit** (user mandate). Every "Commit" step below is replaced by: leave the work uncommitted and append a line to `.superpowers/sdd/progress.md`.
- Android only. Local-first: no cloud, auth, Firebase/Supabase, analytics or IAP.
- Keep changes minimal. Do not change unrelated logic.
- Media lives only at app documents `media/{uuid}.ext`. Reject `..`, absolute and drive-letter paths. Import JSON is capped at 2MB.
- Ask for confirmation before destructive actions only (delete routine, reset, delete-all).
- The timer uses `stepEndsAt` epoch ms, never tick counting.
- A reminder notification opens the runner and never auto-starts it.
- Import shows a preview before writing and never silently overwrites.
- Theme: calm blue/teal, nothing that reads as purple "AI" styling.
- No PII in release logs.
- New Hive fields must be appended with new field indexes and nullable/defaulted reads, so existing encrypted boxes still load.

## Review Focus

1. **A session persisted before Task 2 is restored after the upgrade:** stored `RunnerStep` JSON has no `notes` key. It must load with `notes == ''` and must not crash. (Test in Task 2.)
2. **Undo after the last step was skipped:** the session is already completed and history is written. Undo must not apply (no button shown) and must not write a duplicate history entry. (Test in Task 3.)
3. **A picked image larger than 5MB, or with a non-image extension:** reject it with a message and write nothing to `media/`. (Test in Task 4.)
4. **Deleting a step or routine that has an image:** its media file is removed. Files left behind would otherwise survive in exports. (Test in Task 4.)
5. **Duration typed as `0:00`, `90` or `1:5`:** reject `0:00`. `90` means 90 seconds. `1:5` means 65 seconds. (Test in Task 1.)

---

### Task 1: Step editor: minutes:seconds duration and a Break toggle

Critique: "Duration seconds" input, and `isBreak` is never exposed in the editor.

**Files:**
- Create: `lib/core/duration_input.dart`
- Modify: `lib/features/routines/routine_list_screen.dart` (`_StepDialogState`, ~L757-844)
- Test: `test/core/duration_input_test.dart`, `test/features/routines/step_dialog_test.dart`

**Interfaces:**
- Produces: `int? parseDurationInput(String raw)` returns seconds, or null when invalid or ≤0. `String formatDurationInput(int secs)` returns `m:ss`.

- [ ] **Step 1: Write failing tests**

```dart
expect(parseDurationInput('90'), 90);
expect(parseDurationInput('1:30'), 90);
expect(parseDurationInput('1:5'), 65);
expect(parseDurationInput('0:00'), isNull);
expect(parseDurationInput('abc'), isNull);
expect(parseDurationInput('1:75'), isNull); // seconds part must be < 60
expect(formatDurationInput(65), '1:05');
```

Widget test `step dialog saves break flag and m:ss duration`: enter `2:00`, toggle the "Break" `SwitchListTile`, tap Save. Expect the popped `_StepDraft` to have `durationSecs == 120` and `isBreak == true`. Test through `RoutineEditorScreen` by adding a step, then read the step list text `2:00`.

- [ ] **Step 2: Run, verify it fails.** `flutter test test/core/duration_input_test.dart`. Expected: compile error, function not defined.
- [ ] **Step 3: Implement.** Create the helpers. In the dialog, set the label to `Duration (m:ss)`, set the initial text to `formatDurationInput(step?.durationSecs ?? 60)`, and set the validator message to `Enter a time like 5:00`. Add a `SwitchListTile(title: Text('Break'))` backed by a `bool _isBreak` state field, and pass `_isBreak` into `_StepDraft`.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: No commit.** Append to the progress ledger.

### Task 2: Runner shows step notes and a completion summary with Run again

Critique: notes never show in the runner, and the end of a run is a flat "Done" with no summary.

**Files:**
- Modify: `lib/features/runner/runner_models.dart` (`RunnerStep`), `lib/features/runner/runner_screen.dart` (L~100 snapshot build, `_RunnerBody`)
- Test: `test/features/runner/session_controller_test.dart`, `test/features/runner/runner_screen_test.dart`

**Interfaces:**
- Produces: `RunnerStep.notes` (`String`, default `''`, serialized as `'notes'`).
- Consumes: `currentDailyStreak(entries, now)` from `lib/services/history_stats.dart`.

- [ ] **Step 1: Write failing tests**
  - `RunnerStep.fromJson without notes key defaults to empty`: `RunnerStep.fromJson({'stepId':'s','title':'t','durationSecs':5}).notes == ''`.
  - Widget `runner shows notes of current step`: start with a step whose notes are `'Use cold water'`. Expect `find.text('Use cold water')`.
  - Widget `completed runner shows summary and Run again`: complete a 2-step session. Expect `find.text('Routine complete')`, a text containing `2 steps`, and `find.text('Run again')`. Tapping Run again leaves the session in phase `running` at index 0.
- [ ] **Step 2: Run, verify they fail.**
- [ ] **Step 3: Implement.** Add `notes` to `RunnerStep` (constructor default `''`, toJson/fromJson). Pass `s.notes` when building the snapshot in `runner_screen.dart`. In `_RunnerBody`, render the notes under the title when they are non-empty. When completed, replace the bare Done with: `Routine complete`, then `N steps · <elapsed>` (elapsed = `stepEndsAtMs - startedAtMs`), then the streak line, then `FilledButton('Run again')`, which calls `notifier.start(session.routineId, session.steps)`, and `TextButton('Done')`.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: No commit.** Append to the ledger.

### Task 3: Undo for Skip

Critique P1: a skip has no undo.

**Files:**
- Modify: `lib/features/runner/session_controller.dart`, `lib/features/runner/runner_screen.dart`
- Test: `test/features/runner/session_controller_test.dart`, `test/features/runner/runner_screen_test.dart`

**Interfaces:**
- Produces: `bool get canUndoSkip`, `void undoSkip()` on `SessionController`.

- [ ] **Step 1: Write failing tests**
  - `undoSkip restores previous step with its remaining time`: start a [60s, 60s] session, advance the clock 20s, `skip()`, then `undoSkip()`. Expect `currentIndex == 0` and `remainingSecsAt(now) == 40`, with the phase it had before the skip.
  - `undoSkip is unavailable after completion`: on a 1-step session, `skip()` completes it. Expect `canUndoSkip == false`, `undoSkip()` is a no-op, and the history repository has exactly 1 entry.
  - `undo snapshot clears on pause/resume/tick advance`: after a skip, `pause()` sets `canUndoSkip == false`.
- [ ] **Step 2: Run, verify they fail.**
- [ ] **Step 3: Implement.** Keep a private `RunnerSession? _beforeSkip` (memory only, not persisted). Set it in `skip()` only when the skip does not complete the session. Clear it on every other mutation. `undoSkip` re-anchors `stepEndsAtMs = now + savedRemaining*1000` when the session was running. In the UI, after Skip, show a `SnackBar(content: Text('Step skipped'), action: SnackBarAction(label: 'Undo'))` for 4s, and only when `canUndoSkip`.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: No commit.** Append to the ledger.

### Task 4: Step images

SRS: per-step optional image. The `RoutineStep.imagePath` field already exists and is already exported and validated by the backup service.

**Files:**
- Create: `lib/services/media_store.dart`
- Modify: `lib/features/routines/routine_list_screen.dart` (`_StepDialog`, `_StepDraft`, save path ~L676, step/routine delete), `lib/features/runner/runner_models.dart` (`RunnerStep.imagePath`), `lib/features/runner/runner_screen.dart`
- Test: `test/services/media_store_test.dart`

**Interfaces:**
- Produces: `class MediaStore { MediaStore(String appDocsPath); Future<String> importImage(File source); Future<void> delete(String? relativePath); File? resolve(String relativePath); }`. `importImage` returns the relative path `media/{uuid}.{ext}` or throws `MediaRejected(String reason)`. Allowed: `.jpg .jpeg .png .webp`, at most `5 * 1024 * 1024` bytes. `mediaStoreProvider` is a `FutureProvider<MediaStore>` built from `getApplicationDocumentsDirectory()`.
- Consumes: reuse the canonicalize/sandbox logic in `BackupService._resolveMediaFile` (`backup_service.dart:107`). Move it into `MediaStore.resolve` and have `BackupService` call it. It keeps the same rejection rules, and the existing sandbox test must still pass.

- [ ] **Step 1: Write failing tests** (temporary directory as app docs)
  - `importImage copies png into media with uuid name`: the result matches `RegExp(r'^media/[0-9a-f-]{36}\.png$')` and the file exists.
  - `importImage rejects >5MB` and `rejects .gif/.exe`: both throw `MediaRejected`, and `media/` is still empty.
  - `delete removes file; delete(null) and delete('../x') are no-ops`.
  - `resolve rejects ../, absolute, C:\` returns null (same cases as the existing backup sandbox test).
- [ ] **Step 2: Run, verify they fail.**
- [ ] **Step 3: Implement** `MediaStore`, then wire it in. In the step dialog, add an "Add image" button (`FilePicker.pickFile(type: FileType.image)`, the same API used in `settings_screen.dart:143`), a thumbnail with a remove action, and a SnackBar for `MediaRejected.reason`. Carry `imagePath` through `_StepDraft` into the save. When a step or routine is deleted, call `MediaStore.delete` for each of its steps' `imagePath`. In the runner, show `Image.file(resolve(path))` above the title (max height 180, `semanticLabel: step.title`).
- [ ] **Step 4: Run** `flutter test`, including `backup_service_test.dart`. Expected: all pass.
- [ ] **Step 5: Security pass.** Run `/security-review` on the diff (it covers file input from outside the app). No commit; append to the ledger.

### Task 5: Voice guidance (text-to-speech)

SRS: optional voice guidance at step start. The earlier Settings toggle was removed because nothing was wired to it. This task brings it back with a real implementation.

**Files:**
- Modify: `pubspec.yaml` (add `flutter_tts`), `lib/data/repositories/settings_repository.dart`, `lib/features/settings/settings_controller.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/runner/runner_screen.dart`
- Create: `lib/services/voice_guide.dart`
- Test: `test/services/voice_guide_test.dart`

**Interfaces:**
- Produces: `abstract class VoiceGuide { Future<void> announce(RunnerStep step); }`. Implementations: `TtsVoiceGuide` (flutter_tts) and `SilentVoiceGuide`. `voiceGuideProvider` returns `Silent` when the setting `voiceGuidance` (bool, default `false`) is off.
- Produces: `String announcementFor(RunnerStep step)` returns `'Break, 5 minutes'` for a break, otherwise `'<title>, <n> minutes'` (or `'<n> seconds'` when under 60).

- [ ] **Step 1: Write failing tests** for `announcementFor`: `(title 'Stretch', 300s) → 'Stretch, 5 minutes'`, `(45s) → 'Stretch, 45 seconds'`, `(isBreak, 60s) → 'Break, 1 minute'`. Add a fake-guide runner widget test: when `currentIndex` changes, `announce` is called once per step, and it is not called while paused or on restore.
- [ ] **Step 2: Run, verify they fail.**
- [ ] **Step 3: Implement.** Add the dependency (`flutter pub add flutter_tts`), the setting with its Settings `SwitchListTile('Voice guidance')`, and the call in the runner, triggered by a `ref.listen` on `sessionControllerProvider` when `currentIndex` changes. shortcut: speaks only while the app is in the foreground. Speaking from the foreground-service isolate is a later upgrade if users ask.
- [ ] **Step 4: Run** `flutter analyze && flutter test`. Expected: clean and all pass.
- [ ] **Step 5: No commit.** Append to the ledger.

### Task 6: Share a single routine (templates)

SRS: save or share a routine as a template, and import it. Import already accepts the backup format and always creates fresh IDs, so a single-routine export is the template.

**Files:**
- Modify: `lib/services/backup_service.dart` (`buildExportMap`), `lib/features/routines/routine_list_screen.dart` (card overflow menu)
- Test: `test/services/backup_service_test.dart`

**Interfaces:**
- Produces: `Future<Map<String, Object?>> buildExportMap({String? routineId})`. Null means everything (current behavior). When set, the map contains only that routine plus its steps, schedules and media. History is never included.

- [ ] **Step 1: Write failing test** `export single routine contains only that routine and validates`: create 2 routines and export with `routineId: r1.id`. Expect `routines.length == 1` and every step's `routineId == r1.id`, and `validateImport(jsonEncode(map))` passes. Importing it into an empty store creates 1 routine with new IDs.
- [ ] **Step 2: Run, verify it fails.**
- [ ] **Step 3: Implement** the filter. Add an overflow item `Share routine` that writes `<name>.flowly.json` to a temporary directory and calls `SharePlus.instance.share` (copy the pattern at `settings_screen.dart:130`).
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: No commit.** Append to the ledger.

### Task 7: History chart (last 7 days)

SRS: charts of progress and total time. No chart dependency; plain bars are enough.

**Files:**
- Modify: `lib/services/history_stats.dart`, `lib/features/routines/routine_list_screen.dart` (`_HistoryStats`)
- Test: `test/services/history_stats_test.dart`

**Interfaces:**
- Produces: `List<int> dailyTotalsSecs(Iterable<HistoryEntry> entries, DateTime now, {int days = 7})`. Oldest first, `length == days`, and buckets use local calendar days of `endedAt`.

- [ ] **Step 1: Write failing tests:** entries ending today (300s), yesterday (120s + 60s) and 8 days ago give `[0,0,0,0,0,180,300]`. An entry at 23:59 local time lands in that day, not the next.
- [ ] **Step 2: Run, verify it fails.**
- [ ] **Step 3: Implement** the function, plus a `Row` of 7 bars whose heights are relative to the max, with weekday initials and a `Semantics(label: '<weekday>: <n> minutes')` on each bar for TalkBack. Read the `dataviz` skill before styling.
- [ ] **Step 4: Run** `flutter test`. Expected: all pass.
- [ ] **Step 5: No commit.** Append to the ledger.

### Task 8: Release readiness and device verification

**Files:**
- Modify: `android/app/build.gradle.kts` (`namespace`/`applicationId` set from `com.example.flowly` to the user's chosen id, release `signingConfig` read from `android/key.properties`), `.gitignore` (`android/key.properties`, `*.jks`), `pubspec.yaml` (`description`), `README.md` (replace the template text with what the app is and how to build, test and release it)

- [ ] **Step 1: Ask the user** for the application id and whether a release keystore exists. Both are user decisions; do not invent them.
- [ ] **Step 2: Apply the config.** Moving the Kotlin `MainActivity` package must accompany the `namespace` change.
- [ ] **Step 3: Verify** `flutter analyze` is clean, `flutter test` passes, and `flutter build apk --release` succeeds (debug build too if there is no keystore yet).
- [ ] **Step 4: Device run.** Run `flutter test integration_test -d <device>` and the full Device Checklist in `documentation/TESTING.md`, plus: image step survives export→delete-all→import, voice guidance speaks on step change, Undo skip, Run again. Record pass/fail per item in the ledger. Items still unverified on device (Task 1 APK, Task 4 foreground service, Task 7 integration) get closed here.
- [ ] **Step 5: Final review.** Use `superpowers:requesting-code-review` on the whole uncommitted diff, then `superpowers:verification-before-completion`. No commit.

---

## Required Skills

| When | Skill | Why |
|---|---|---|
| Every Flutter command | `flowly-flutter` (project, `.claude/skills/flowly-flutter/`) | SDK path, analyze/test/device commands, the no-commit rule |
| Running the plan | `superpowers:subagent-driven-development` or `superpowers:executing-plans` | Task-by-task execution with review gates |
| Each task | `superpowers:test-driven-development` | Every task starts from a failing test |
| A test fails unexpectedly | `superpowers:systematic-debugging` | Find the root cause before patching |
| Task 4 (file input), Task 6 (share) | `security-review` | External files and outbound sharing |
| Tasks 2, 3, 7 UI | `frontend-design`, `dataviz` (Task 7) | Runner polish and the chart, following the critique |
| End of each task / plan | `superpowers:requesting-code-review`, `superpowers:verification-before-completion` | Evidence before saying "done" |
| Copy review (optional) | `humanizer` | Runner and summary strings |

There is no Flutter-specific skill installed. The `.impeccable` commands the critique mentions (`/impeccable layout` and others) are not in this session's skill list. Use `frontend-design` instead, or reinstall impeccable if you want those commands.
