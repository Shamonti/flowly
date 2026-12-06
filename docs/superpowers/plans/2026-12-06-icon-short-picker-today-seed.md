# Flowly: app icon, short-version picker, Today tab, owner routines, home cleanup

## Context
Flowly is replacing the owner's current routine app (screenshots in `docs/reference/routinery-screenshots/`). This change:
- gives Flowly a real launcher icon, replacing the default Flutter one;
- turns "short version" from a fixed per-step flag into a picker for one run;
- removes the duplicate bottom-bar entry (History and Progress both open `HistoryScreen`);
- loads the owner's Morning Routine and Night Ritual exactly as they are in the screenshots;
- tidies the home screen.

Decisions already made: remove the search bar and the A–Z sort button. Replace Progress with a **Today** plan tab. Seed the routines **automatically once on launch**. Give both routines **daily notification** reminders (07:10 and 20:00).

Follow the `flowly-flutter` skill for SDK path and commands. Hard rule: **never commit**.

## 1. App icon (Android, no new dependency)
- New `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`: an adaptive icon with a `<background>`, a `<foreground>` and a `<monochrome>` layer (Android 13 themed icons).
- New `res/values/colors.xml`: `ic_launcher_background` set to the app's primary teal `#0EA5A4`.
- New `res/drawable/ic_launcher_foreground.xml`: a vector "flow" mark, a white rising sun over a wave, inside the 66dp safe zone.
- New `res/drawable/ic_stat_flowly.xml`: a white glyph for the notification small icon. Point `AndroidInitializationSettings('@mipmap/ic_launcher')` in [schedule_reminder_service.dart:64](lib/services/schedule_reminder_service.dart#L64) to `@drawable/ic_stat_flowly`, because an adaptive mipmap shows as a blank square in the status bar.
- Change `android:label` in `AndroidManifest.xml` from `flowly` to `Flowly`.
- shortcut: the legacy `mipmap-*/ic_launcher.png` files stay as the Flutter logo, so API 24–25 devices still show it. Upgrade by adding `flutter_launcher_icons` if those devices matter.

## 2. Short-version picker
Today the ⋮ menu's "Start short version" starts a run straight away and drops every step flagged `skipInShort` ([routine_list_screen.dart:1323-1349](lib/features/routines/routine_list_screen.dart#L1323), [runner_screen.dart:105](lib/features/runner/runner_screen.dart#L105)).

New behaviour:
- The menu item "Start short version…" appears whenever the routine has 2 or more steps. It opens a modal bottom sheet (`_ShortVersionSheet` in `routine_list_screen.dart`).
- The sheet has one `CheckboxListTile` per step, showing its title and duration. Boxes start checked for every step without `skipInShort`, so the saved flag becomes the default selection.
- A live footer shows "Nm · ends HH:MM" and a **Start** button, disabled while nothing is selected.
- The selection applies to that run only and is never saved.
- `RunnerScreen`: replace `bool shortVersion` with `Set<String>? onlyStepIds` and filter with `steps.where((s) => onlyStepIds!.contains(s.id))`. Order still comes from the repository.
- `_startRunner(context, routine, {Set<String>? onlyStepIds})` passes it through.
- A run that survives an app kill keeps its picked steps without extra work, because `RunnerSession.steps` is persisted.
- Callers to update: `_startRunner` and `runner_screen_test.dart` (the only users of `shortVersion`). The editor's "Skip on busy days" toggle stays and still sets the default selection.

## 3. Home cleanup
In `RoutineListScreen` ([routine_list_screen.dart:91-114](lib/features/routines/routine_list_screen.dart#L91)):
- Remove the `Row` with the `TextField` and the `GradientIconButton` for sorting.
- Remove `_query`, `_sortAz`, the query filter, the A–Z sort, and the `No routine matches` empty text.
- Keep the All/To do/Done filter.
- Remove `_addMorningSample` and the "Use Morning sample" button, since seeding replaces them.

## 4. Bottom bar: History and Today
- `_HomeNavBar`: replace `onProgress` with `onToday`. The item becomes `Icons.view_timeline_outlined` with the label "Today".
- History still opens `HistoryScreen` (Runs/Progress tabs inside it stay).
- New `lib/features/schedule/today_screen.dart` (`TodayScreen`), using the same back header and cards as `HistoryScreen`. Each active schedule that fires today gets one card, sorted by time:
  - the routine icon and name
  - "7:10 – 8:32am · 1h 22m", where the end is start plus the step total
  - a ✓ if the routine was finished today (`routineIdsDoneOn` from `history_stats.dart`), otherwise "Starts in 2h 5m", "Now" or "Missed"
  - a play button that uses `_startRunner`
- The footer shows routines with no schedule today as "Anytime".
- The empty state says "No routines scheduled today" and points to the editor's Reminders section.
- Data:
  - a new `schedulesProvider` (FutureProvider) over `scheduleRepository.listActive()`
  - the existing `routinesProvider`, `routineStepsProvider`, `historyEntriesProvider`
  - make `_matchesRepeat` in [schedule_calculator.dart:24](lib/services/schedule_calculator.dart#L24) public as `scheduleFiresOn(pattern, day)` and reuse it
- Export `_startRunner`, `_iconFor` and `_parseColor` so `today_screen.dart` can use them. Either move `TodayScreen` into `routine_list_screen.dart` as another class, the way `HistoryScreen` lives there, or make those three helpers public. Pick moving it in to match the current pattern.

## 5. Seed the owner's routines (once, on launch)
New `lib/services/owner_routines_seed.dart` with `Future<void> seedOwnerRoutines(RoutineRepository, StepRepository, ScheduleRepository, SettingsRepository)`.
- Call it from `main.dart` after `HiveBootstrap().init()` and **before** `ReminderScheduler.rescheduleAll`, so the new schedules are registered with Workmanager on the same launch.
- Guard it with `settings.flag('seed.ownerRoutinesV1')` and set the flag at the end.
- Skip a routine if one with the same name, ignoring case, already exists, so it never duplicates.
- Morning Routine: icon `sunny`, color `#F97316`. Daily schedule `07:10`, `active: true`, `alarm: false`. Total 1h 22m 35s (4955 s).
  1. Have warm water, 5m 5s (305 s)
  2. Meditation, 6m, *skip in short*
  3. Plan and visualize the day in sun, 3m, *skip in short*
  4. Exercises and make the bed, 8m, *skip in short*
  5. Shower then namaj, 20m
  6. Meal Preparation, 8m
  7. Getting dressed, 5m
  8. Eat breakfast, 10m
  9. Brush, 2m 30s
  10. Skin Care, Makeup, Hijab, 15m
- Night Ritual: new icon `night`, color `#2563EB`. Daily schedule `20:00`. Total 2h 50m 30s (10230 s).
  1. Play music, 5m
  2. Talk to family, 15m
  3. Eat dinner, 15m
  4. Ginger Tea, 3m
  5. Journaling, 3m
  6. Bedtime meditation, 10m
  7. Isha prayer, 15m
  8. Meal Preparation & House Chores, 30m
  9. Stretch then soft learning, 45m
  10. Get ready for tomorrow, 5m
  11. Brush, 2m 30s
  12. Skincare, 5m
  13. Visualization, 2m 30s
  14. Envision your future self, 1m
  15. Set alarm, 30s
  16. Make bed, 3m
  17. Reading, 10m
- Add `_Choice('Night', 'night')` to `_icons` and `'night' => Icons.bedtime_outlined` to `_iconFor`.
- IDs come from the existing `uuid` package.
- The Workmanager background isolate reads schedules from Hive, so seeded reminders fire with no extra wiring.

## 6. Documentation
- `docs/reference/routinery-screenshots/README.md`: update the status column. The Morning and Night lists become "Seeded on first launch", and the short version becomes "Per-run picker; the flag sets the default".
- Save this plan as `docs/superpowers/plans/2026-12-06-icon-short-picker-today-seed.md`.

## 7. Tests
- `test/services/owner_routines_seed_test.dart` (new, in-memory repos like `test/support/memory_settings_repository.dart`):
  - 2 routines with 10 and 17 steps, in order
  - totals of 4955 s and 10230 s
  - Morning steps 2–4 flagged `skipInShort`
  - 2 daily schedules at `07:10` and `20:00`
  - a second run adds nothing
  - an existing "Morning Routine" is skipped
- `test/services/schedule_calculator_test.dart`: cases for `scheduleFiresOn` (daily, weekdays and weekends on a Saturday).
- `test/widget_test.dart`:
  - Rewrite the short-version test: the menu item appears with 2+ steps and is hidden with 1. Opening it shows checkboxes pre-checked from `skipInShort`. Unchecking every box disables Start.
  - New test: home has no `TextField` and no sort tooltip.
  - New test: the "Today" tab lists a scheduled routine with its time range and shows ✓ once it is done today.
  - Keep the existing History test, which still taps the History tooltip.
- `test/features/runner/runner_screen_test.dart`: the short test uses `onlyStepIds`.
- `integration_test/flowly_happy_paths_test.dart`: should still pass unchanged, because seeding lives only in `main.dart`. Confirm by running it.

## Verification
1. `flutter analyze`: no issues.
2. `flutter test`: all green.
3. Build a debug APK and install it on the device using the `flowly-flutter` skill steps, then check by hand:
   - the launcher shows the new icon, and the themed icon is right with Material You on;
   - the first launch shows Morning Routine (10 steps, 1h 22m) and Night Ritual (17 steps, 2h 50m);
   - a relaunch does not duplicate them;
   - the Today tab shows 7:10–8:32am and 8:00–10:50pm;
   - the short-version sheet pre-checks 7 of 10 Morning steps, and a run uses only the checked ones;
   - the home screen has no search bar or sort button;
   - a test reminder, made by temporarily editing a schedule to 2 minutes ahead, shows the new small icon.
4. `flutter test integration_test` on the device.

Files touched: `routine_list_screen.dart`, `runner_screen.dart`, `main.dart`, `schedule_calculator.dart`, `schedule_reminder_service.dart`, `AndroidManifest.xml`, Android res (4 new files), `owner_routines_seed.dart` (new), the tests above, and the 2 docs.
