# Task 1: Bootstrap

Create Flutter Android project, Riverpod, theme, folder layout.

## Requirements

1. Create Flutter project in repo root `D:/PROJECTS/Repositories/flowly` (Android-only). Preserve existing `documentation/` folder.
2. Add Riverpod (`flutter_riverpod`) and wire `ProviderScope` in `main.dart`.
3. Lint: enable `flutter_lints` (default analyzer).
4. Folder layout (create empty/placeholder as needed):

```
lib/
  main.dart
  app.dart
  core/          # theme, routing, errors, secure_storage
  data/
    models/
    local/
    repositories/
  features/
    routines/
    runner/
    schedule/
    history/
    settings/
  services/
test/
integration_test/
```

5. Theme tokens: light/dark, calm blue/teal accent (per SRS). Avoid purple-AI look. English UI.
6. App shell: `MaterialApp` with theme mode placeholder (system or light default OK).
7. ADHD-friendly: large hit targets noted in theme (min button size via theme).

## Out of scope

- Hive, CRUD UI, timer, notifications, import/export, docs rewrite (later tasks).
- iOS, Firebase, analytics.

## Acceptance

- `flutter analyze` clean (or only info-level).
- Project builds for Android target (`flutter build apk --debug` if Android SDK present; else `flutter pub get` + analyze OK).
- Folder layout exists.

## Constraints

- NEVER git commit.
- Minimal changes only.
- No security risks (no secrets in repo, no network SDKs).
