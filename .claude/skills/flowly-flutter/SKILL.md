---
name: flowly-flutter
description: Use before building, analyzing, testing, running or releasing the Flowly Flutter Android app in this repo — gives the SDK path, exact commands, device checklist and the project's hard rules (never commit, security constraints).
---

# Flowly Flutter workflow

## Hard rules
- NEVER commit or push. Leave changes uncommitted; log each finished task in `.superpowers/sdd/progress.md`.
- Android only, local-first: no cloud/auth/analytics/IAP dependencies. Android's OS Auto Backup of the single routines snapshot (`res/xml/*rules.xml`) is the only off-device copy; never widen those rules to the Hive files.
- Security constraints in `.superpowers/sdd/global-constraints.md` and `documentation/SECURITY.md` apply to every change (encrypted Hive, media sandbox `media/{uuid}.ext`, 2MB import cap, no PII in release logs).
- New Hive fields: append new indexes, read as nullable/defaulted.

## Commands (Git Bash)
```bash
export PATH="/d/PROJECTS/tools/flutter/bin:$PATH"
flutter pub get
flutter analyze                 # must be clean
flutter test                    # unit + widget
flutter test integration_test -d <device-id>   # needs emulator/device
flutter devices                 # find <device-id>
flutter run -d <device-id>      # launch the app
flutter build apk --release
```
In PowerShell use `$env:Path = "D:\PROJECTS\tools\flutter\bin;$env:Path"` instead of `export`.

## Where things live
- Models/Hive: `lib/data/models`, `lib/data/local/hive_bootstrap.dart`
- Repos + providers: `lib/data/repositories` (`flowlyBoxesProvider` is the test override root)
- Runner: `lib/features/runner` (`SessionController`, wall-clock `stepEndsAtMs`)
- Services: `lib/services` (backup/import validation, reminders, foreground task, delete-all)
- Tests mirror `lib/` under `test/`; fakes (`FakeClock`, `FakeSessionRepository`) in `test/features/runner/session_controller_test.dart`.

## Verifying on device
Run the Device Checklist in `documentation/TESTING.md`. If no device is available, say so explicitly in the ledger — do not report device behavior as verified.
