# Task 6 report: Validated JSON import/export + media sandbox + delete-all

## Status: complete (uncommitted)

## What was built

- `lib/services/import_validator.dart`: pure, fail-closed validator for untrusted
  export JSON. Enforces 2MB file cap, schema version, max 500 steps total /
  500 per routine / 200 routines, max string lengths, strict field types,
  `timeOfDay`/`repeatPattern`/color regex checks, and media rules: media
  `path` is only ever used to read the extension (whitelisted audio/image
  extensions), is rejected if absolute (unix/windows) or containing `..`,
  and media bytes are capped at 5MB and read from a separate base64 `media`
  map keyed by `mediaKey` (never trusted as a real filesystem path).
- `lib/services/backup_service.dart`: builds the export map (routines +
  steps + schedules, with any on-disk step media embedded as base64) and
  writes a shareable temp JSON file; `commitImport` always creates brand
  new routines/steps/schedules with fresh UUIDs and writes any imported
  media to `<app documents>/media/{uuid}.ext`, so nothing is ever
  overwritten and nothing from the import file chooses its own disk path.
- `lib/services/delete_all_service.dart`: cancels all scheduled reminders,
  clears routines/steps/schedules/history and the active session, and
  deletes the `media/` directory. Settings and the encrypted Hive key are
  preserved.
- `lib/features/settings/settings_screen.dart` + `settings_controller.dart`:
  Settings screen with theme mode (system/light/dark, persisted and wired
  into `app.dart`'s `MaterialApp.themeMode`), a "mute voice guidance"
  toggle (off/unmuted by default), Export (file_picker-free, uses
  `share_plus` share sheet), Import (file_picker -> size check -> validate
  -> preview dialog listing name + step count per routine -> explicit
  confirm -> commit; errors shown, never a silent overwrite), Delete all
  data (type `DELETE` to enable the destructive button), and app version
  (hardcoded constant in `lib/core/app_info.dart`, matches `pubspec.yaml`).
- Reachable from the routine list app bar via a new Settings icon.
- Added `ScheduleRepository.listAll()` (needed by delete-all) and
  `SettingsRepository` (theme/TTS prefs, stored in the existing encrypted
  `meta` Hive box, no new box/adapter).
- New deps: `file_picker`, `share_plus`, `path_provider` (was transitive,
  now direct), `uuid` (was transitive, now direct). No analytics/cloud/IAP
  packages.

## Tests

- `test/services/import_validator_test.dart` (new, 14 tests): golden
  accept (with and without embedded media), oversized file, malformed
  JSON, bad schema version, bad field types, bad duration type, >500 total
  steps, and a `media path traversal` group covering `..`, absolute unix
  path, absolute Windows path, disallowed extension, oversized media
  blob, and unknown `mediaKey`.
- Fixed `test/widget_test.dart`: added `_FakeSettingsRepository` override
  and `listAll()` on the existing fake `ScheduleRepository` (both required
  by the new provider wiring; app previously hardcoded `ThemeMode.system`
  so this wasn't needed before).
- `flutter test`: all 43 tests pass (all 9 test files). `flutter analyze`:
  no issues.

## Concerns / not done

- No real TTS engine exists in the codebase yet, so the "mute" toggle is
  forward-looking plumbing (persisted setting, no audio to mute yet).
- Export embeds media as base64 inside the JSON (no zip), so very large
  media could still push an export file past typical sharing limits; this
  is only a size/UX concern on export, not a security gap (the 2MB/5MB
  caps are enforced on **import**, which is the untrusted direction).
- Import always appends as new routines rather than offering a merge/
  replace choice — the simplest way to satisfy "never silent overwrite."
- Did not add Android manifest permissions for file_picker/share_plus:
  both use modern scoped-storage/share-sheet APIs that shouldn't need
  extra permissions, but this is unverified on an actual device/emulator
  (no Android runtime available in this environment).

## Report path

`D:/PROJECTS/Repositories/flowly/.superpowers/sdd/task-6-report.md`

## Task 6 important finding fix

- Wrapped import flow failures in `settings_screen.dart` with a generic
  SnackBar: `Import failed. Please try again.`
- Made `BackupService.commitImport` best-effort atomic for rows and media
  created during that call: on any failure it deletes newly created schedules,
  steps, routines, and imported media files, then rethrows for the UI catch.
- Added `test/services/backup_service_test.dart` covering rollback when a step
  write fails after routine/media creation.
- Cleared analyze infos in `test/services/import_validator_test.dart`.

## Task 6 important finding verification

- `flutter test`: all 44 tests passed.
- `flutter analyze`: no issues found.
- Cursor lints on touched files: no errors.
- Commit intentionally not created.
