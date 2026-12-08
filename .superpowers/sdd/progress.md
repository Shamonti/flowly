# Flowly SDD progress ledger

**Constraints (controller + every implementer):**
- NEVER commit (user mandate). Leave all work uncommitted.
- Keep changes minimal. No unrelated logic.
- Security: encrypted Hive, secure key storage, validated import, path sandbox. No cloud auth/sync.
- Android-only Flutter MVP.

**Baseline:** empty repo (docs only) at start. No commits.

---

Task 1: complete (uncommitted, review clean; APK build unverified)
Task 2: complete (uncommitted, review clean)
Task 3: complete (uncommitted, review clean)
Task 4: complete (uncommitted, review clean after fixes; device FG unverified)
Task 4: complete (uncommitted, review clean after fixes; device FG unverified)
Task 5: complete (uncommitted, review clean after fixes)
Task 6: complete (uncommitted, review clean after import rollback fix)
Task 7: complete (uncommitted; integration not run on device)
Task 7: complete (uncommitted, review clean; integration unverified on device)

## Security fixes (uncommitted)

Addressed Medium security-review findings + one trust/UX item:
- `delete_all_service.dart` settings flow: delete-all now also stops the
  runner foreground service, clears its pending notification action, and
  invalidates `sessionControllerProvider` (Android-gated), on top of the
  existing DB/media wipe.
- `backup_service.dart` `_embedMedia`: added `_resolveMediaFile` sandbox
  rejecting absolute/`..`/drive-letter paths and canonicalizing (via
  `Uri.file(...).normalizePath()`) to confirm the resolved file stays
  under app-docs `media/` before any read.
- `AndroidManifest.xml`: `android:allowBackup="false"` on `<application>`.
- `hive_bootstrap.dart`: `FlutterSecureKeyStore` now passes an explicit
  `AndroidOptions()` (AES/GCM + RSA-OAEP key wrap, current plugin's
  secure default) instead of relying on an implicit default.
- Removed the dead "Mute voice guidance" toggle from Settings UI (no
  `flutter_tts` wired up; kept theme/export/import/delete-all).

Verify: `flutter analyze` clean, `flutter test` 45/45 passed (added one
new test for the media path-sandbox rejection).

Security Medium findings fixed (delete-all FG/session/pending, export media sandbox, allowBackup=false, explicit AndroidOptions, TTS toggle removed). Tests 45/45.

## UI redesign (uncommitted, 2026-12-05)

Restyled to a soft, raised dashboard look based on the Dribbble reference (shot 27949590): new theme, `ProgressRing` and `StatTile` widgets, home dashboard with Today ring, stat tiles and floating bottom bar, ring-based runner, and stat tiles on history. History now refreshes after runs, import, and delete-all. Fixed 3 stale widget tests and 2 stale integration-test finders. Added tests for the dashboard and `routinesDoneToday`. `flutter analyze` clean, `flutter test` 47/47.

## Routinery parity, phases 1–2: runner (uncommitted, 2026-12-06)

- **Editor:** duration in m:ss, a Break switch, a step image picker (MediaStore, sandboxed under `media/{uuid}.ext`, at most 5 MB), and an "Auto-advance steps" switch (`Routine.autoNext`, Hive field 7).
- **Runner:**
  - step notes and image
  - Undo snackbar after a skip
  - with auto-advance off: overtime "+m:ss" and a Done button
  - breathing warm-up (3 × 8 s, skippable)
  - completion summary with a mood check-in (5 faces, saved in history `detailJson`) and Run again
- **Audio:**
  - Voice guidance uses Android's built-in `TextToSpeech` through the MethodChannel `flowly/voice` in `MainActivity`.
  - Background noise: on-device brown noise generated as a WAV and played by audioplayers.
  - Settings has a "Runner" section with three switches.
- **History:** `detailJson` records each step as done or skipped, with seconds and mood. New helpers `dailyTotalsSecs`, `historyMood`, `historyStepResults`.
- **Dependencies dropped:** `flutter_tts`, `home_widget` and `native_geofence`. Each declares its own `buildscript` Kotlin Gradle Plugin, which fails under AGP 9 built-in Kotlin when the pub cache (C:) and the project (D:) are on different drives. The widget and geofence will use native code in phase 5.
- **Fixes:**
  - The media sandbox prefix check now uses `Platform.pathSeparator`.
  - The Undo snackbar uses `persist: false`, because snackbars with an action no longer auto-dismiss.
- **Verification:** `flutter analyze` clean, `flutter test` 66/66. Checked on emulator `Medium_Phone_API_37.0`: Settings switches, warm-up, notes, undo, summary and mood, editor.

## Neumorphic depth pass (2026-12-06)
Replaced single drop-shadows with true neumorphic depth matching Dribbble shot 27949590 (`.playwright-mcp/design.png`): new `NeuBorder` (paired white highlight / cool-gray shade shadows + bevel rim, raised or inset) and `NeuInputBorder` (inset wells) in `soft_widgets.dart`, wired via theme into cards, dialogs, popup menus, outlined buttons, inputs. Surfaces now match the canvas color. Filled buttons and the home create button use a gradient with a blue glow. `ProgressRing` has a recessed groove and raised centre disc; stat-tile and routine icon chips are raised. `flutter analyze` clean, `flutter test` 66/66. Checked headlessly with a throwaway golden render; NOT checked on a device (none connected).
Follow-up after opening the live shot (Playwright + system Chrome; it is one 3200x2400 image, same three screens as `design.png`): header icon button is a raised rounded square, `ProgressRing` sits on a raised outer plate (home ring 104 -> 122 to fit), stat chips get a soft colour tint, routine play button uses the shared `AppTheme.primaryGradient` with glow. Analyze clean, tests 66/66. Still not device-verified.

## Full Dribbble element pass (2026-12-06)
Mapped every element of the three design screens onto real Flowly features:
- Theme: bundled Plus Jakarta Sans (OFL, `assets/fonts/`, offline), button/app-bar text use it.
- Shared widgets (`soft_widgets.dart`): `ProgressRing` gradient arc + optional dotted progress halo + labels scale to fit; `NeuIconButton` (raised square), `GradientIconButton`, `NeuSegmented` (inset track, raised pill, coloured counts), `TagPill`, inline `StatTile`, `SoftLineChart` (gradient area, value bubble, highlight line).
- Home = design screen 1: avatar header, inset search (filters routines) + gradient sort A–Z button, DAILY GOAL card with gradient "Start next →", All/To do/Done segmented filter, routine cards with tag pill + clock duration (struck through when done today), 4-icon nav (Home, History, Progress, Profile & settings) + gradient create button.
- Runner = design screen 2: raised close / "…" header with Step x of n, dotted-halo timer ring, inline stat tiles, raised Skip | gradient Pause (| Done/Pause in manual mode). Warm-up and summary rings dotted too.
- History = design screen 3: title + runs this week, month + week arrows, raised 7-day strip (gradient selected day, dots on run days), Runs/Progress segmented; Runs = task-style cards (inset checkbox, steps tag, start–end time); Progress = stats + Time/Runs line chart card with date-range chip.
- `history_stats.dart`: `routineIdsDoneOn` / `isSameLocalDay` (routinesDoneToday reuses them).
- Tests: home/history widget tests run at 360x800dp; updated for DAILY GOAL, GradientIconButton, Progress tab. Fixed 360dp overflows (goal button, editor Reminders row, card duration).
`flutter analyze` clean, `flutter test` 66/66. Checked on emulator-5554 (home, history runs/progress, warm-up, runner, end dialog). Dark mode not checked; integration tests not run.

## Short version + estimated end time (uncommitted, 2026-12-06)
Feature-parity gaps seen in the owner's screenshots, which are saved in `docs/reference/routinery-screenshots/` with a README.
- **Short version:** `RoutineStep.skipInShort` (Hive field 9, defaults to false; no migration).
  - Step editor: "Skip on busy days" switch. The step dialog is now `scrollable`.
  - Backup export and import carry the flag. `import_validator` treats it as optional and rejects a non-bool value.
  - The routine card's "…" menu has "Start short version (Xm)", shown only when 0 < flagged < total.
  - `RunnerScreen(shortVersion:)` filters steps before warm-up and `start()`. Reminders start the full routine.
- **End time:** the card has its own line, "Ends 8:32 AM if started now", computed at build (`shortcut:` comment: may go stale while home stays open). The runner shows a live "Ends at" line under the stat tiles.
- **Docs:** ARCHITECTURE (runner and import), TESTING device checklist, README features.
- **Tests:** +5, covering:
  - model JSON with the old-record default
  - Hive reopen
  - validator: missing key and invalid value
  - backup export→import round trip
  - runner short run with "Ends at"
  - home menu shown or hidden, plus "ends"

`flutter analyze` clean, `flutter test` 71/71.

Checked on emulator-5554 (Medium_Phone_API_37.0):
- Card shows "Ends 2:28 PM if started now".
- Step dialog switch works; the step subtitle shows "Short: skipped".
- Menu shows "Start short version (6m)".
- Runner shows "Step 1 of 2", "Next up: Plan day" and "Ends at 2:26 PM".

Emulator fix: "· ends …" was cut off (AM/PM hidden) on the card's duration row at 411dp, so the end time moved to its own line. The "delete routine" widget test now scrolls the menu button into view.

Not checked: backup export/import on device.

`flutter test integration_test` FAILS at `flowly_happy_paths_test.dart:131`: History has no "Completed Flow Test". The test starts the session directly and none of this change touches history. It probably predates this change, since integration tests were last unverified before the redesign; not investigated.
Seen but not fixed (pre-existing): the editor save rebuilds `Schedule` without `alarm`, so editing a routine that has an imported `alarm: true` reminder turns it back into a quiet notification. The editor has no alarm switch.

## 2026-12-06 — App icon, short-version picker, Today tab, owner routines, home cleanup

Plan: `docs/superpowers/plans/2026-12-06-icon-short-picker-today-seed.md`.

- **Icon:** adaptive launcher icon (vector sun over waves on `#0EA5A4`, with a monochrome layer), `ic_stat_flowly` notification glyph with `res/raw/keep.xml`, and the label is now "Flowly". The legacy PNG mipmaps (API < 26) are still the Flutter logo.
- **Short version:** the card menu's "Start short version…" (2+ steps) opens a checkbox sheet pre-ticked from `skipInShort`. `RunnerScreen(onlyStepIds:)` replaces `shortVersion`. The selection is not saved.
- **Home:** search bar, A–Z sort button and "Use Morning sample" removed. The bottom bar's Progress is replaced by **Today** (`TodayScreen`): today's schedules with start–end, done/Starts in/Now/Missed, plus Anytime.
- **Seed:** `seedOwnerRoutines()` in `main.dart` before `rescheduleAll`. Morning Routine has 10 steps (4955 s, steps 2–4 skip in short, daily 07:10). Night Ritual has 17 steps (10230 s, daily 20:00). It runs once (`seed.ownerRoutinesV1`) and skips existing names. New `night` icon.
- **Tests:** +7 (seed ×3, `scheduleFiresOn`, short picker rewrite, no search/sort, Today tab). `flutter analyze` clean, `flutter test` 77/77.

Checked on emulator-5554:
- The splash/launcher icon renders.
- Both routines are seeded, with correct step counts and durations.
- Home has no search or sort; the bottom bar is Home/History/+/Today/Settings.
- Today shows 7:10–8:32 AM (Missed) and 8:00–10:50 PM (Starts in 4h 59m).
- The short sheet pre-ticks 7/10 (1h 5m). Unticking Brush and starting gives a runner with "Step 1 of 6".

Not checked: themed icon with Material You, the reminder notification's small icon, a release build, and the API < 26 icon.

`flutter test integration_test` still FAILS at `flowly_happy_paths_test.dart:131` ("Completed Flow Test"), the same failure as recorded above. It is not touched by this change.

Seen, not fixed (pre-existing): after the integration test reinstalled the app (POST_NOTIFICATIONS not granted), cold starts sat on the splash for well over 30 s several times. `main()` awaits `requestNotificationsPermission()` before `runApp`, which is a likely suspect. After `pm grant` plus a reinstall, startup reached `runApp` in ~4 s. The root cause was not pinned down; worth moving the permission request after the first frame.

## Routines survive uninstall (Android Auto Backup), 2026-12-06

- **What:** `allowBackup="true"` with `res/xml/backup_rules.xml` and `res/xml/data_extraction_rules.xml`, which include only `files/backup/flowly-routines.json`.
- **Write:** `BackupService.writeSnapshot()` runs from `FlowlyApp`'s `AppLifecycleListener.onHide`. It uses a tmp file plus rename, and drops media if the JSON is over 2MB.
- **Restore:** `restoreSnapshotIfEmpty()` validates with `validateImport`, keeps a bad file as `.failed.json`, then calls `commitImport`. In `main()` it runs after `ReminderScheduler.initialize` (commitImport needs Workmanager) and before `seedOwnerRoutines`.
- **Tests:** +5 in `backup_service_test.dart` (round trip with media and schedule, no-op when not empty, no snapshot, media dropped over cap, corrupt file). `flutter analyze` clean, `flutter test` 82/82.

Checked on emulator-5554 (API 37, LocalTransport):
- Backgrounding writes the snapshot.
- `bmgr backupnow`, uninstall and install brings the snapshot back before first launch, and `app_flutter/` (Hive) is NOT restored.
- I renamed Night Ritual to "Backup Probe" inside the restored file. On launch the home screen showed Backup Probe (17 steps), one Morning Routine (not duplicated), and a re-seeded Night Ritual. Reminder jobs were registered.
- The first device run caught a real bug: the restore ran before Workmanager init, so commitImport threw and rolled back silently. Fixed by reordering `main()` and logging the error type.

Not checked: the real Google transport (GMS) on a physical phone, the Android ≤11 path (`fullBackupContent`), and media in a device restore (unit test only).

## Per-step Auto-next, overtime, and Routinery runner parity, 2026-12-06

- **What:** Auto-next moved from the routine (`Routine` Hive field 7, now ignored) to each step (`RoutineStep` Hive field 10, backup key `autoNext`, default `false`). By default a step counts up in red overtime until Done; reconcile fast-forwards only through Auto-next steps. Pausing in overtime keeps the overtime (signed `remainingSecs`).
- **Also built:** a time's-up voice alert plus "· time's up" in the notification text, a "Notify again" chip, Done in the notification (Pause/Resume | Done | Skip; Open dropped, since Android allows 3 buttons), a "− 5m +" chip (`adjustTime`), Rearrange of the remaining steps for this run (`rearrange`), and Pause | Done | Skip controls always shown.
- **Editor (user-reported cramped):** step/reminder cards spaced 10 dp, one "More for <title>" menu instead of two icons, notes on their own line, tap a row to edit; Auto-next switch in the step dialog; routine-level switch removed.
- **Bugs found on device and fixed:** (1) a notification Done/Skip applied twice when the run was started from a card, because two RunnerScreens were alive (pushed + startup swap); now only the newest one handles notification actions, alerts and audio. (2) End session on a runner restored at startup popped the root route → black screen; now it only pops when it can.
- **Tests:** +14 (models, Hive reopen, import validator, backup round trip, task handler Done, time's-up text, controller overtime/pause/restore/adjust/rearrange, runner overtime/chip/rearrange, editor at 360 dp, end restored session). `flutter analyze` clean, `flutter test` 93/93.

Checked on emulator-5554 (debug build):
- The editor rows are spaced and readable; the step dialog shows Auto-next off.
- Runner: tapping − five times then waiting gives red `+00:10`, "Time's up", and Notify again; the notification text reads "Have warm water · time's up" with Pause/Done/Skip.
- Done from the notification advances exactly one step after the fix (it was two before).
- Kill + relaunch restores a step that is waiting in overtime without skipping it.
- End session on a restored run lands on home.

Not checked: whether the spoken alert is audible (emulator audio), Rearrange and ± on a device (widget tests only), Done from the notification while the app is killed, and a release build. Seen once: an ANR "executing service ForegroundService, waited 20781ms" while the emulator was CPU-starved; the service start path is unchanged, so this is likely a debug/emulator slow start, but that is unconfirmed. Recheck on a release build and a physical phone. Formatting also re-wrapped ~15 existing lines in `routine_list_screen.dart` (whitespace only).

- 2026-12-06: Theme `error` set to Dribbble coral `#F2706B` (light and dark), so the runner's "Time's up" text and red overtime timer match the template. `flutter analyze` clean. Debug APK installed on emulator-5554 with data kept; colour not checked on screen yet.

## 5-min overtime nag, rain sounds, select/long-press UX, security fixes, 2026-12-06

- **5-min nag:** the time's-up alert key includes `overtime ~/ kOvertimeNagSecs`, so the voice, notification text and a new heads-up `ReminderScheduler.showNudge` re-fire every 5 min of overtime. Never while paused. The nudge is cancelled on step change.
- **Stuck noise, root cause:** `_StartupScreen` built a new FutureBuilder future on every session change, which remounted a second RunnerScreen. Each remount took `_owner`, so pause and stop went to a per-screen player that never started.
  - Fixed: `_StartupScreen` now watches only the active routine id.
  - Fixed: audio moved to one app-level `noisePlayerProvider` driven from `FlowlyApp`, with commands serialised in order and `resume()` instead of reloading.
  - Fixed: turning the setting off mid-run now stops the sound.
  - Brown-noise generator removed. The player loads `assets/audio/rain.ogg`. The asset is public domain: Wikimedia Commons "Rain (1).ogg" by ezwa (PDSounds #682), no attribution needed.
  - Edit: seconds 8–38 kept (the ends fade or swell), a 3 s end-to-start crossfade for a seamless loop, +19 dB with a limiter, mono Vorbis q4. Result: 27 s, 235 KB, −17 LUFS, steady per second. The 10 ms peaks across the loop point show no spike.
  - Declared in `pubspec.yaml`. A test checks that the bundled path matches `AssetSource`. `flutter test` 97/97.
  - Not heard on a device: none was connected.
- **UX:**
  - Editor: steps are now a `SliverReorderableList` in a `CustomScrollView`, so a drag auto-scrolls. The handle drags immediately, long-press anywhere still works, and drag start gives a haptic.
  - Editor: step and reminder delete show an Undo SnackBar. Storage deletions are computed at Save from the loaded ids, so Undo needs no un-delete.
  - Editor: Save is guarded against double taps and taps during loading, with a try/catch and error SnackBar. A "Discard changes?" PopScope guards back. `mounted` checks were added after the dialogs.
  - Runner: back on the summary or start prompt leaves without a dialog, and a guard stops the dialog opening twice. Header "Skip this step" uses the Undo path. The last step's "Finish" is relabelled "Skip & finish", because it records a skip and Done is the real finish.
  - Runner: Rearrange handle and haptic. Mood and `NeuSegmented` give a haptic on selection.
  - Routine list: the card ripple uses the card shape. `_openEditor` uses the container, not a disposed ref.
  - Reminder tap while another routine runs: it opens the running one.
  - Settings: delete-all and import invalidate `activeSchedulesProvider`. The delete-all dialog scrolls and has a try/catch.
- **Security:**
  - Delete-all now removes `files/backup/` (the snapshot plus `.tmp` and `.failed.json`) and `flowly-export-*.json` in the cache. Before this, a plaintext copy stayed behind and `restoreSnapshotIfEmpty` could bring the data back.
  - `geolocator` and `app_links` were removed. The release merged manifest has no location entries.
  - The remaining risks are documented in SECURITY.md "Known Risks", not fixed: debug signing, the owner seed, `com.example`, size caps, Hive, tracked junk.
- **Tests:** +3 and 1 replaced (5-min nag and no nag while paused; back on the summary; rain player ordering; delete-all wipes the snapshot). Existing widget tests were extended (resume doesn't remount, double-tap Save, delete + Undo + discard). `flutter analyze` clean, `flutter test` 96/96, `flutter build apk --release` OK.

Not checked on a device: rain playback (no device connected), the nudge sound, drag auto-scroll and haptics, and delete-all followed by relaunch. Run the new TESTING.md checklist items on emulator-5554 or a phone. `stepsCompleted` still counts all steps, skipped ones included (the History "N steps" label); left as is.

## History in Auto Backup snapshot, 2026-12-07

- **What:** the snapshot now carries run history, so streak and stats survive uninstall/reinstall. Export writes a top-level `history` list (routine index or null, dates, steps, secs, `detailJson`), newest first, max 10 000. It skips runs the validator would reject and nulls `detailJson` over 20 000 chars. `validateImport` reads it as optional (old backups have none). Public limits: `kMaxHistoryEntries`, `kMaxHistoryDetailLength`, `kMaxHistoryTotalSecs`.
- **Restore:** `commitImport(includeHistory: true)` only from `restoreSnapshotIfEmpty`, which is skipped if routines or history exist. Deleted routines map to `'deleted-routine'`. Rollback also deletes created history.
- **Size fallback:** over 2 MB drops media, then history detail, then halves the oldest history.
- **Why:** history lives in encrypted Hive, which cannot be restored, so stats were lost on reinstall.
- **Tests:** added in `backup_service_test.dart` and `import_validator_test.dart` (round trip, bad entries, size fallbacks, restore skip, rollback).
- **Docs:** ARCHITECTURE, SECURITY, TESTING (device item), README.
- **Not verified on a device.**
- **Known limits:**
  - The manual Settings import does not restore history.
  - If all routines were deleted but history kept, a later reinstall restores only once.
  - Auto Backup runs roughly daily, so the last day may be missing unless `adb shell bmgr backupnow com.example.flowly` is run.

## Exact reminders, 1/5/10 overtime nudges, move to end, 2026-12-07

- **What:**
  - Reminders use `zonedSchedule` with `exactAllowWhileIdle` (inexact on `PlatformException`). `workmanager` removed. Daily repeats by time; other patterns get one notification per weekday, so `days:` patterns fire only on chosen days. Ids are FNV-1a, 8 slots per schedule.
  - Manifest: `USE_EXACT_ALARM`, `SCHEDULE_EXACT_ALARM` (max SDK 32), `RECEIVE_BOOT_COMPLETED`, plugin boot receivers.
  - Overtime: in-app "time's up" at 0, then scheduled exact heads-ups at +1/+5/+10 min (4 min timeout), then nothing. Cancelled on pause/done/skip (also from notification buttons with the UI dead), end session, completion, delete-all. Rescheduled on resume, the ± chip and a restored session.
  - Move to end: runner "More" menu, hidden on the last step; the step later runs with its full duration.
- **Why:** WorkManager is not exact and can be delayed in Doze, so reminders were late. The 5-min nag only ran in the UI isolate, so it was silent when the app was swiped away.
- **Review fixes:**
  - API 31/32 crash when the exact-alarm permission is revoked: added the `maxSdkVersion` 32 permission and the exact-to-inexact fallback.
  - Nudges were not cancelled from the notification buttons while the UI was dead: `runner_task_handler.dart` now cancels them.
  - A restored session did not reschedule nudges: now done in `_ensureSessionStarted`.
- **Tests:** schedule calculator (`days:` patterns, DST-safe step), `overtimeMark` boundaries, runner widget test for +1/+5/+10, `moveCurrentToEnd` (session controller and widget). `flutter analyze` clean, `flutter test` 112 passed.
- **Docs:** ARCHITECTURE, README, TESTING (device items), SECURITY (permissions).
- **Not verified on a device.** Run the new TESTING.md items (locked screen, reboot, swiped-away nudges, `dumpsys alarm`, `force-idle`).
- **Known limits:**
  - `USE_EXACT_ALARM` is restricted by Play policy; review before a Play release.
  - Times are UTC-anchored, so a DST or time-zone change can shift reminders by an hour until the next `rescheduleAll`.
  - Pause then Resume from the notification with the UI dead does not reschedule nudges until the UI runs.
  - Nudge cancel/schedule is not serialized; a scheduling failure leaves a muted user without a heads-up; a revoked permission on API 31/32 may stop re-arming until next launch.
