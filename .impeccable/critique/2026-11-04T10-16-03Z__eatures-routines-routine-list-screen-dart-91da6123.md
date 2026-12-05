---
target: flowly runner and routine list
total_score: 21
max_score: 40
na_heuristics: 
p0_count: 0
p1_count: 3
target_identity: "file:D:\\PROJECTS\\Repositories\\flowly\\lib\\features\\runner\\runner_screen.dart+lib\\features\\routines\\routine_list_screen.dart"
timestamp: 2026-11-04T10-16-03Z
slug: eatures-routines-routine-list-screen-dart-91da6123
closed: true
---
# Critique: Flowly runner + routine list

**Targets:** `lib/features/runner/runner_screen.dart`, `lib/features/routines/routine_list_screen.dart`
**Mode:** Operate (task UI: pick routine, run timed steps)
**Platform:** Flutter / Android (native)

## Design Health Score

| # | Heuristic | Score | Key Issue |
|---|-----------|-------|-----------|
| 1 | Visibility of System Status | 2 | Timer + "Step X of Y" only; no progress ring, upcoming step, or strong paused chrome |
| 2 | Match System / Real World | 2 | "Next" means skip; editor asks raw seconds; history shows `routineId` |
| 3 | User Control and Freedom | 3 | Exit confirm + pause solid; skip has no undo / no previous step |
| 4 | Consistency and Standards | 3 | Clean Material 3; patterns hold across list, editor, runner |
| 5 | Error Prevention | 2 | Delete sits beside Start; skip can fire with one tap; empty start fails silent |
| 6 | Recognition Rather Than Recall | 2 | History IDs; step notes never surface in runner; app bar icon-only |
| 7 | Flexibility and Efficiency | 2 | One-tap play OK; no pin/favorites, no bulk, no deep shortcuts |
| 8 | Aesthetic and Minimalist Design | 2 | Sparse and usable, but generic seed-teal ListTile cards, not authored |
| 9 | Error Recovery | 2 | Delete/exit confirms help; load errors dump raw `$error` |
| 10 | Help and Documentation | 1 | Empty sample helps once; runner/list teach almost nothing after |
| **Total** | | **21/40** | **Acceptable** |

## Design Specificity Verdict

**LLM assessment:** Low specificity. Seed teal (`#0F8B8D`), Material 3 defaults, `Card` + `ListTile` rows, and a centered MM:SS timer could ship as any habit/timer app unchanged. Flowly's real product idea (guided multi-step routines with reminders + kill-safe foreground session) barely shows in the chrome. Color/icon on a routine is the only identity signal, and even those are text dropdowns in the editor, not visual picks.

**Deterministic scan:** not applicable (native platform)

**Visual overlays:** not applicable (native platform; no emulator UI on screen this run; critique from source + theme)

## Overall Impression

Bones are honest Operate UI: list → play → big timer → pause/next. Trustworthy under the hood (session restore, exit confirm, reminder start prompt). Biggest miss: the *run* feels like a stock stopwatch, and the *list* treats Start as a trailing icon while the whole row opens Edit. Users will learn it, then never love it.

## What's Working

1. **Runner focus.** One step title, one clock, two actions. Intrinsic task load stays low during a timed step.
2. **Empty state.** Icon, clear headline, Create + Morning sample. Better than a blank list.
3. **Dangerous exits gated.** End-session and delete-routine dialogs say what you lose.

## Priority Issues

### [P1] List primary action is Edit; Start is a side icon next to Delete
- **Why it matters:** Thumb hits the card to "do the thing," lands in editor. Start and Delete share the trailing cluster; mis-tap kills a routine.
- **Fix:** Make Start the primary row action (full-width play affordance or leading CTA). Move Delete into overflow / long-press / editor. Show total duration + next reminder on the card.
- **Suggested command:** `/impeccable layout`

### [P1] Runner status is under-communicated for a timed multi-step flow
- **Why it matters:** User mid-routine needs "how far," "what's next," and clear paused vs running without reading button labels. Text "Step 2 of 5" is weak under glance + interruption.
- **Fix:** Progress ring or bar tied to step (and optional routine). Show next step title under the clock. Distinct paused treatment (dim clock, Pause → Resume already exists; amplify visually). Surface step notes when present.
- **Suggested command:** `/impeccable layout` (then `/impeccable animate` for ring tick if wanted)

### [P1] "Next" is a skip with no undo
- **Why it matters:** Label says advance; behavior burns the current step. Accidental tap during a sweaty/one-handed session has no recovery. `markDone` exists in controller but UI never offers a clearer Done vs Skip split.
- **Fix:** Rename to "Skip" (or "Done" for intentional complete). Optional confirm on early skip, or short undo snackbar that restores prior step.
- **Suggested command:** `/impeccable clarify`

### [P2] History speaks IDs; list hides useful context
- **Why it matters:** "Completed routine-1733…" forces recall. Cards only show step count, not length or schedule.
- **Fix:** Persist/display routine name on history entries; card subtitle: `3 steps · 9m · Daily 7:00`.
- **Suggested command:** `/impeccable clarify`

### [P2] Visual world is category-default
- **Why it matters:** Operate mode allows familiar Material, but brand still needs one authored detail (type, timer craft, list rhythm). Seed-fromSeed alone reads as scaffold.
- **Fix:** Own the runner as the hero surface (typographic timer, break vs focus atmospheres). Keep list quieter. Skip purple/glow fashion; stay teal if that's the product, but craft it.
- **Suggested command:** `/impeccable typeset` or `/impeccable bolder` (scoped to runner)

## Cognitive Load

Failed checklist items: visual hierarchy on list (edit vs start), working memory (history IDs; notes absent in runner), progressive disclosure (editor is one long form: identity + steps + reminders).

**3 failures → moderate.** Runner itself is low load; list + history raise it.

Decision points over 4 options: routine card (tap / play / delete / navigate elsewhere via app bar) sits at the edge.

## Emotional Journey

- **Peak should be:** completing last step.
- **Actual end:** flat "Done" button, no summary (time spent, steps finished, streak nudge). Valley.
- Mid-run: calm enough; Break is a tiny label only, so breaks don't feel restorative.
- Accidental end-session: dialog helps; still scary copy ("progress lost") with no pause-and-leave option.

## Persona Red Flags

**Casey (Distracted mobile):** Start control is top-trailing, not thumb-primary. Delete beside Start. No glanceable progress if Casey peeks during a walk. Runner controls centered mid-screen: OK-ish, but list FAB fights with card trailing icons.

**Jordan (First-timer):** Icon-only History/Settings. "Next" ≠ skip mental model. Tap card ≠ start. Empty state saves them once; after Morning sample, no coach marks on play vs edit.

**Riley (Stress tester):** Start with zero steps: `_startSession` returns silent (spinner then nothing useful if somehow entered). History empty is a dead sentence. Skip last step completes with no fanfare. Raw error strings on load failure.

## Minor Observations

- Step dialog: duration as "Duration seconds"; no minutes UI; `isBreak` never exposed in editor (Break badge in runner is mostly dead for hand-built routines).
- Color/icon pickers are text dropdowns, not swatches/glyphs.
- FAB hidden when empty (OK); also hidden while loading/error (Create unreachable until reload succeeds).
- Completed runner offers only Exit; no "run again."
- App bar close on runner is good; title is routine name (recognition win).

## Questions to Consider

- What if the routine card's whole body started the run, and edit lived behind a pencil?
- Does Flowly want to feel like a calm coach or a precise stopwatch?
- What should the last three seconds of a step feel like?
