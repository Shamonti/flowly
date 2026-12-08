# Flowly

Flowly is a routine timer for Android. It walks you through a routine one step at a time, keeps time by the wall clock so it stays correct with the screen off or after the app is killed, and stores everything on the device.

**Platform:** Android only · **Stack:** Flutter, Riverpod, Hive (AES-encrypted) · **Backend:** none, local-first

---

## Table of contents

- [Features](#features)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Getting started](#getting-started)
- [Testing](#testing)
- [Project structure](#project-structure)
- [Security and privacy](#security-and-privacy)
- [Contributing](#contributing)
- [Documentation](#documentation)

## Features

| Area | What it does |
|------|--------------|
| **Runner** | Shows a countdown ring per step, a "Next up" line, time left in the routine and a live "Ends at" time. Controls: Pause/Resume, Done, Skip, ±1 min, reordering the remaining steps for this run, and "Move to end" to push the current step to the back (it runs again with its full time). |
| **Auto-next / overtime** | Steps with Auto-next on move to the next step when their time runs out. Steps with it off (the default) keep counting up in red until you tap Done. A voice says "time's up" and a heads-up notification appears at zero, then exact heads-ups follow at +1, +5 and +10 minutes, even with the app swiped away. Pause, Done or Skip (also from the notification) cancels them. |
| **Rain sounds** | Optional rain loop while a routine runs (Settings → Rain sounds). It pauses and resumes with the run and stops when it ends. |
| **Background timer** | A foreground-service notification with Pause/Resume, Done and Skip buttons. A tap while the app is dead is applied when the app reopens. |
| **Short version** | "Start short version…" lets you choose which steps to run this time. Steps marked "Skip on busy days" start unticked. |
| **Today plan** | Lists today's scheduled routines with their start and end times and whether each is done. Routines with no schedule appear under "Anytime". |
| **Reminders** | Reminders every day, on weekdays or on weekends, as a notification at the exact time (exact alarms, also after a reboot; custom day patterns fire only on the chosen days) (the stored "alarm" flag is not used yet: no full-screen alarm). A reminder asks you to confirm before the routine starts. |
| **History & stats** | Completed runs, total focus time, streak, and routines finished today. |
| **Backup** | JSON export and validated import. An Android Auto Backup snapshot keeps your routines and stats when you reinstall the app. |
| **Owner routines seed** | The first launch adds a Morning Routine (07:10) and a Night Ritual (20:00), only once. |

## Architecture

```mermaid
flowchart TB
    UI[Flutter screens and widgets] --> State[Riverpod providers and controllers]
    State --> Repos[Repositories]
    State --> Services[Domain and platform services]
    Repos --> Hive[(Encrypted Hive boxes)]
    Services --> Hive
    Services --> Android[Foreground service · Notifications · Exact alarms]
```

Key design decisions:

- **Wall-clock timing.** A session stores `stepEndsAt` as epoch milliseconds and does not count ticks. Missed ticks after backgrounding, screen-off or a process kill are worked out again from the clock.
- **Repository isolation.** The UI never touches Hive directly. Tests and integration tests swap in their own storage by overriding `flowlyBoxesProvider`.
- **Untrusted import.** Imported JSON is fully validated before anything is written. If a write fails, the import rolls back.
- **Append-only schema.** New Hive fields get new indexes and are read as nullable or defaulted, so older records and backups still load.

The full design, with sequence diagrams for the runner, reminders and backup flows, is in [documentation/ARCHITECTURE.md](documentation/ARCHITECTURE.md).

## Tech stack

| Concern | Package |
|---------|---------|
| State management | `flutter_riverpod` |
| Persistence | `hive`, `hive_flutter` (AES cipher) |
| Key storage | `flutter_secure_storage` (Android Keystore) |
| Background timer | `flutter_foreground_task` |
| Notifications / scheduling | `flutter_local_notifications`, `timezone` |
| Import / export | `file_picker`, `share_plus`, `path_provider` |
| Audio | `audioplayers` |
| Lints | `flutter_lints` |

## Getting started

### Prerequisites

- Flutter SDK with Dart `^3.13.7` (see [pubspec.yaml](pubspec.yaml))
- Android SDK and an emulator or a physical device
- Java and Gradle as required by the Flutter Android toolchain

### Setup

```bash
git clone https://github.com/Shamonti/flowly.git
cd flowly
flutter pub get
```

### Run

```bash
flutter devices                 # find a device id
flutter run -d <device-id>
```

### Build

```bash
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/`. Build outputs and APKs are git-ignored.

## Testing

```bash
flutter analyze                               # must be clean
flutter test                                  # unit + widget tests
flutter test integration_test -d <device-id>  # end-to-end, needs a device
```

| Layer | Covers |
|-------|--------|
| Unit | Models, repositories, import validation, backup rollback, schedule calculator, history stats, session timing (Auto-next, overtime, restore, ±1 min, rearrange) |
| Widget | Home dashboard, routine editor, short-version picker, Today tab, history, runner controls, restore on startup |
| Integration | Create a routine → run it → check history → export → clear data → import → check it came back |

Background behaviour (screen-off timing, notification actions after a process kill) has to be checked by hand on a physical device. The steps are in the device checklist in [documentation/TESTING.md](documentation/TESTING.md).

## Project structure

```
lib/
├── main.dart, app.dart     # Bootstrap: Hive init, restore, seed, reminder reschedule
├── core/                   # Theme, shared widgets, clock, duration parsing
├── data/
│   ├── local/              # Hive bootstrap, encrypted boxes
│   ├── models/             # Routine, RoutineStep, Schedule, HistoryEntry
│   └── repositories/       # Repository layer + Riverpod providers
├── features/
│   ├── routines/           # Home, Today, History, routine editor
│   ├── runner/             # Runner screen, SessionController
│   └── settings/           # Settings screen and controller
└── services/               # Backup/import, reminders, foreground task, voice, seed
test/                       # Mirrors lib/
integration_test/           # End-to-end happy paths
documentation/              # Architecture, security, testing
```

## Security and privacy

- Hive boxes are encrypted with AES. The key is created on the device and kept in the Android Keystore.
- There are no accounts, no network backend, no analytics and no in-app purchases.
- Imports are capped at 2 MB, checked against a schema and against path traversal, and media files are saved only under `media/{uuid}.ext`.
- Android Auto Backup is limited to one plaintext snapshot of routines and run history. Settings and the encrypted boxes are never backed up.

The threat model and accepted risks are in [documentation/SECURITY.md](documentation/SECURITY.md).

## Contributing

1. Make a branch from `master`.
2. Keep `flutter analyze` clean and `flutter test` passing. Add tests next to the code you change, in the matching folder under `test/`.
3. Follow the layering: screens → providers/controllers → repositories/services. No Hive calls from widgets.
4. Schema changes add new Hive fields; never renumber or reuse an old index.
5. Do not add cloud, auth, analytics or IAP dependencies. The app is local-first on purpose.
6. Write commit messages in the [Conventional Commits](https://www.conventionalcommits.org/) style (`feat:`, `fix:`, `chore:`).

## Documentation

| Doc | Purpose |
|-----|---------|
| [ARCHITECTURE.md](documentation/ARCHITECTURE.md) | Layers, runner/reminder/backup flows, UI structure |
| [SECURITY.md](documentation/SECURITY.md) | Threat model, mitigations, accepted risks |
| [TESTING.md](documentation/TESTING.md) | Test commands, coverage, device checklist |
| [docs/reference/](docs/reference/) | UI reference screenshots |

## License

There is no license file yet. All rights reserved by the author.

Bundled third-party assets:
- Plus Jakarta Sans: SIL OFL 1.1, see `assets/fonts/OFL.txt`.
- `assets/audio/rain.ogg`: public domain, no attribution required. Source: ["Rain (1).ogg"](https://commons.wikimedia.org/wiki/File:Rain_(1).ogg) by ezwa (PDSounds.org record 682, 2008, released by the author into the public domain; Commons templates `{{PD-author|ezwa}}` and `{{PD-pdsounds.org}}`). Edited for the app: seconds 8–38 kept, the last 3 s crossfaded into the start so it loops seamlessly, +19 dB with a limiter, re-encoded as mono Vorbis q4 (27 s, 235 KB).
