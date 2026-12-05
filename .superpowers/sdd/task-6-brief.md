# Task 6: Validated JSON import/export + media path sandbox + delete-all

## Requirements

1. Export JSON (local/share sheet); no auto-upload.
2. Import: schema validate (version, types, max steps e.g. 500, max string lengths); reject unknown/absolute paths; strip `../`.
3. Cap JSON ~2MB and media size.
4. Media only under app documents `media/{uuid}.ext`; import copies bytes in.
5. Import preview: show name + step count before write; never silent overwrite.
6. Settings: theme, TTS mute (TTS off by default or toggle), delete-all local data (confirm + type name), app version.
7. Unit tests: import validator rejects traversal/oversized/bad types; accepts golden fixture.

## Constraints

- NEVER git commit.
- Logging: no PII/routines content in release logs.
