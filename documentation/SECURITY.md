# Flowly Security

## Scope

Flowly MVP is local-only. Its one off-device copy is Android's own Auto Backup of a routines snapshot to the user's Google account (see Shipped Mitigations). It has no account system, no cloud sync, no Firebase or Supabase backend, no analytics SDK, and no in-app purchase flow. Security work focuses on protecting local routine data, keeping timer behavior predictable, and treating imported files as untrusted input.

## Threat Model

Primary risks:

- Local data disclosure if the device backup or app storage is copied.
- Malicious or malformed JSON import files.
- Path traversal or unsafe media writes from imported data.
- Accidental destructive actions by the user.
- Background timer drift after screen off, process kill, or missed ticks.
- Permission misuse for notifications and foreground services.
- Sensitive information appearing in release logs.

Out of scope for the MVP:

- Remote account takeover.
- Cloud storage authorization.
- Server-side tenant isolation.
- Payment fraud.
- Analytics consent and telemetry pipelines.

## Shipped Mitigations

- **Encrypted local storage:** Hive boxes are opened with `HiveAesCipher`.
- **Secure key storage:** The Hive AES key is generated once and stored with `flutter_secure_storage`.
- **Import validation before write:** JSON imports are parsed and structurally validated before any routine, step, schedule, or media file is created.
- **Import size cap:** JSON import is rejected above 2MB.
- **Media sandbox:** Imported media is written only under app documents in `media/{uuid}.ext`.
- **History validation:** the optional `history` list is capped at 10 000 entries. Each entry needs a null or in-range `routine` index, ISO `startedAt`/`endedAt` with end not before start, `stepsCompleted` 0 to 500 (`kMaxStepsPerRoutine`), `totalTimeSecs` 0 to 7 days (`kMaxHistoryTotalSecs`), and an optional string `detailJson` of at most 20 000 chars. Any bad entry rejects the whole import.
- **Traversal rejection:** Import validation rejects unsafe media paths such as `../`.
- **No silent overwrite:** Imports create new routine, step, and schedule IDs. Existing data is not overwritten.
- **Rollback on failed import:** If an import write fails after partial creation, newly created records and media are removed.
- **Destructive confirmations:** Routine delete, session end, and delete-all require explicit confirmation. Delete-all requires typing `DELETE`.
- **Delete-all coverage:** Delete-all stops the foreground timer service, clears pending notification actions, resets the in-memory session, then removes routines, steps, schedules, history, active session state, reminders, imported media, the plaintext Auto Backup snapshot folder (`files/backup/`, including `.tmp` and `.failed.json`), and `flowly-export-*.json` files left in the cache (`DeleteAllService.deleteLocalFiles`). Removing the snapshot matters: otherwise `restoreSnapshotIfEmpty` re-imports everything on the next launch. The cloud copy of the snapshot is replaced at Android's next backup pass. Settings and the encryption key remain.
- **Android Auto Backup limited to one file:** `allowBackup="true"` with `res/xml/backup_rules.xml` (Android 11 and lower) and `res/xml/data_extraction_rules.xml` (Android 12+). Both include only `files/backup/flowly-routines.json`, so nothing else is backed up. That file is a plain-JSON routines snapshot (routines, steps, schedules, media and run history; no settings) written by `BackupService.writeSnapshot()` whenever the app is hidden. The encrypted Hive boxes and the `flutter_secure_storage` key are never backed up: the Keystore key cannot leave the device, so restored boxes would be unreadable.
  - **Accepted risk:** the snapshot is plaintext in app-private storage and in the user's Google account backup. Google end-to-end encrypts device backups only when the phone has a screen lock.
  - **Restore safety:** on launch, `restoreSnapshotIfEmpty()` passes the snapshot through the same `validateImport()` as a user import. It runs only when no routines and no history exist. A file that fails validation is kept as `flowly-routines.failed.json` and never imported.
- **Export media sandbox:** Export only embeds media files that resolve under app documents `media/`; absolute paths and `../` are skipped.
- **Foreground service visibility:** Active timers run with a foreground notification and Pause/Done/Skip controls.
- **Reminder safety:** Scheduled reminder notifications open a start prompt. They do not auto-start a routine without user confirmation.
- **Release log posture:** Do not add routine titles, notes, paths, or imported JSON contents to release logs.

## Permission Use

- `POST_NOTIFICATIONS` is used for routine reminders and active timer controls.
- `USE_EXACT_ALARM` (and `SCHEDULE_EXACT_ALARM`, declared with `maxSdkVersion="32"`) lets routine reminders and overtime nudges fire at the exact time. `USE_EXACT_ALARM` is a restricted permission under Play policy and needs review before a Play release.
- `RECEIVE_BOOT_COMPLETED` and the notification plugin's boot receiver re-arm scheduled reminders after a reboot.
- `FOREGROUND_SERVICE_SPECIAL_USE` is used to keep active routine timers visible and controllable while the app is backgrounded.
- The MVP does not request network, contacts, calendar, account, payment, or location permissions. The unused `geolocator` and `app_links` packages were removed (2026-12-06), so their manifest entries no longer merge in.

## Known Risks (reviewed 2026-12-06, not yet fixed)

- **High: release builds are signed with the debug key** (`android/app/build.gradle.kts` `signingConfig = signingConfigs.getByName("debug")`). Add a `key.properties`-based release config before distributing an APK.
- **High: owner's personal routines ship in every install.** `lib/services/owner_routines_seed.dart` seeds named routines with exact times and religious-practice steps on first launch. `docs/reference/routinery-screenshots/` (tracked in git) shows real routine data. Fine for a personal build; gate or remove it before sharing the APK or repo.
- **Medium: application id is `com.example.flowly`.** Play rejects it, and it can collide with other test apps.
- **Medium: size caps disagree.** One media file may be 5MB, but an import is capped at 2MB, so an export with a large image can't be re-imported. The snapshot silently drops all media when over 2MB.
- **Medium: Hive 2.x / hive_flutter 1.x are unmaintained.** Consider `hive_ce`.
- **Low: `HiveBootstrap().init()` in `main.dart` has no error handling.** A lost secure-storage key can crash launch.
- **Low: tracked files that shouldn't be in git:** `_adb_out.txt` and `android/build/reports/`. The root `.gitignore` has no `android/build/` or `.env*` entry.
- **Accepted:** the Auto Backup snapshot and export files are plaintext JSON.

## Manual Security Checks

- Try importing invalid JSON, oversized JSON, unsupported schema versions, and media paths with `../`.
- Confirm import preview appears before write.
- Confirm routine delete, session end, and delete-all require explicit confirmation.
- Confirm delete-all removes routines, history, schedules, session state, and imported media, then force-stop and relaunch the app and confirm nothing is restored from the snapshot.
- Confirm release builds do not log routine names, notes, media paths, or import payloads.
