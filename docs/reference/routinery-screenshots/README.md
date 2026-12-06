# Reference screenshots: the owner's current routines

Taken 2026-12-06 from the routine app the owner uses today, kept as a reference for Flowly feature parity. They are reference only and are not app assets.

| File | Shows | Flowly status |
|------|-------|---------------|
| `morning-stats.jpg` | Morning Routine stats: current and max streak, total days, streak saver, average start time and duration, month calendar | Not built yet (streaks and the calendar are out of scope) |
| `morning-list-top.jpg` | Morning Routine step list: header with start–end time and total, "+ Short version" chip, "Start Timer · Ends at …" | Seeded on first launch (10 steps, 1h 22m 35s, daily 07:10). Short version and end time are built |
| `morning-list-short.jpg` | The same list scrolled. Struck-through steps are the ones left out of the short version | Built as a per-run picker ("Start short version…"); "Skip on busy days" sets which steps start unticked |
| `night-list-top.jpg` | Night Ritual, steps 1–8 (17 steps, 2h 50m 30s) | Seeded on first launch (daily 20:00) |
| `night-list-bottom.jpg` | Night Ritual, steps 8–17 | Seeded on first launch |

The seeded data lives in `lib/services/owner_routines_seed.dart`. It runs once (`seed.ownerRoutinesV1` flag) and skips a routine whose name already exists.
| `runner.jpg` | Runner: step timer, ±duration chip, pause/done/skip, "All ends 11:54am", Rearrange | Built: end time, ±1 min chip, Pause/Done/Skip, Rearrange (this run only). Not built: the bottom bar's per-step sound and link, and the collapse (v) button |

Also checked against two screenshots shared in chat on 2026-12-06 (not stored here): a runner in overtime (red `+02:34`, "Notify again") and the task editor (Duration, Routine, Sound during task, Auto-next, Affirmations). Built: per-step Auto-next (default off, so the timer counts up), the red overtime, Notify again (spoken "time's up"), and notes as affirmations. Not built: per-step sound and moving a step to another routine.
