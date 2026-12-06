# Global constraints (all tasks)

- Local-first MVP, no cloud auth/sync, no Firebase/Supabase/analytics/IAP. Exception: OS Auto Backup of `files/backup/flowly-routines.json` only (no SDK, no sign-in).
- Android-only Flutter. Riverpod. Hive + AES. flutter_secure_storage for Hive key.
- NEVER commit (user mandate).
- Keep changes minimal. Do not change unrelated logic.
- Security must ship: encrypted store, validated JSON import, media path sandbox under app documents `media/{uuid}.ext`, reject `../`, cap import size (2MB JSON), no PII in release logs.
- Confirm destructive actions only (delete routine/reset/delete-all).
- Wall-clock timer with `stepEndsAt` epoch ms.
- Schedule notification opens runner; does NOT auto-start until user confirms.
- Import preview before write; never silent overwrite.
- Theme: calm blue/teal; avoid purple-AI look.
