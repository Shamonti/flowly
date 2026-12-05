# Task 3: Routine/step CRUD + reorder + delete confirm

## Requirements

1. Routine list screen: empty state with CTA "Create routine"; list with items when present.
2. Create/edit routine: name, color/icon; steps CRUD with title, durationSecs, notes.
3. Drag reorder steps; persist order.
4. Delete routine: confirm dialog (destructive only). Skip/next stay one-tap later in runner — not this task.
5. First-run: short screen offer sample "Morning" routine or blank; no account wall.
6. Large hit targets (≥48dp primary controls). English UI.
7. Wire to Task 2 repositories via Riverpod.
8. Widget tests: empty list + with items; delete shows confirm.

## Out of scope

Runner/timer, FG service, schedule, history, import/export.

## Constraints

- NEVER git commit.
- Minimal. Use existing theme.
