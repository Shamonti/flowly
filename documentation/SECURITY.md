# Flowly Security

## Scope

Flowly MVP is local-only. It has no account system, no cloud sync, no Firebase or Supabase backend, no analytics SDK, and no in-app purchase flow. Security work focuses on protecting local routine data, keeping timer behavior predictable, and treating imported files as untrusted input.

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
- **Traversal rejection:** Import validation rejects unsafe media paths such as `../`.
- **No silent overwrite:** Imports create new routine, step, and schedule IDs. Existing data is not overwritten.
- **Rollback on failed import:** If an import write fails after partial creation, newly created records and media are removed.
- **Destructive confirmations:** Routine delete, session end, and delete-all require explicit confirmation. Delete-all requires typing `DELETE`.
- **Delete-all coverage:** Delete-all stops the foreground timer service, clears pending notification actions, resets the in-memory session, then removes routines, steps, schedules, history, active session state, reminders, and imported media. Settings and the encryption key remain.
- **Android backup disabled:** `android:allowBackup="false"` so encrypted Hive files are not pulled into cloud device backup by default.
- **Export media sandbox:** Export only embeds media files that resolve under app documents `media/`; absolute paths and `../` are skipped.
- **Foreground service visibility:** Active timers run with a foreground notification and Pause/Skip controls.
- **Reminder safety:** Scheduled reminder notifications open a start prompt. They do not auto-start a routine without user confirmation.
- **Release log posture:** Do not add routine titles, notes, paths, or imported JSON contents to release logs.

## Permission Use

- `POST_NOTIFICATIONS` is used for routine reminders and active timer controls.
- `FOREGROUND_SERVICE_SPECIAL_USE` is used to keep active routine timers visible and controllable while the app is backgrounded.
- The MVP does not request network, contacts, calendar, account, payment, or location permissions.

## Manual Security Checks

- Try importing invalid JSON, oversized JSON, unsupported schema versions, and media paths with `../`.
- Confirm import preview appears before write.
- Confirm routine delete, session end, and delete-all require explicit confirmation.
- Confirm delete-all removes routines, history, schedules, session state, and imported media.
- Confirm release builds do not log routine names, notes, media paths, or import payloads.
