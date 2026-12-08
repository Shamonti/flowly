# Flowly Testing

## Automated Checks

Use the project Flutter SDK:

```bash
export PATH="/d/PROJECTS/tools/flutter/bin:$PATH"
flutter pub get
flutter analyze
flutter test
```

Integration tests are under `integration_test/`:

```bash
export PATH="/d/PROJECTS/tools/flutter/bin:$PATH"
flutter test integration_test
```

For an Android emulator or device:

```bash
export PATH="/d/PROJECTS/tools/flutter/bin:$PATH"
flutter test integration_test -d <device-id>
```

## Coverage by Test Type

- **Unit tests:** Models, Hive repositories, import validation, backup rollback, history stats (including routines finished today), schedule calculator (including `scheduleFiresOn`), owner routines seed (steps, totals, schedules, run-once, name skip), runner task handler (including the durable Done action), time's-up voice text, and session controller timing (per-step Auto-next, overtime, pause in overtime, restore that stops at a waiting step, ±1 min, rearrange).
- **Widget tests:** Home dashboard (Today progress, stat tiles, disabled Start without steps, no search or sort), routine list, create flow, delete confirmation through the card menu, short-version picker, Today tab, history screen, restored session startup (resume doesn't remount the runner), reminder startup, create flow with a double-tapped Save (one routine), Edit routine step rows at 360 dp (no overflow, Edit/Delete menu, delete + Undo, back asks to discard), and runner screen controls (Pause | Done | Skip, red overtime with Notify again, the 5-minute overtime re-alert and none while paused, back on the summary without a dialog, the ±1 min chip, Rearrange).
- **Service tests added 2026-12-06:** rain player ordering (a pause/resume burst applied in order, source loaded once, using a fake `AudioPlayer`) and delete-all file wipe (snapshot folder and exports removed, nothing restores).
- **Integration tests:** Create a routine, add two short steps, complete a run through the session controller, verify history, export, clear local data, import, and verify restoration.

## Running on the Emulator

An Android Virtual Device named `Medium_Phone_API_37.0` exists on the development machine:

```bash
"$LOCALAPPDATA/Android/Sdk/emulator/emulator.exe" -avd Medium_Phone_API_37.0 &
export PATH="/d/PROJECTS/tools/flutter/bin:$PATH"
flutter run -d emulator-5554
```

## Device Checklist

Run these on a physical Android device before release:

- **Screen off timer:** Start a two-step routine whose first step has Auto-next on, turn the screen off for longer than the first step, turn the screen on, and confirm the runner advances by wall-clock time.
- **Overtime (default):** Run a step with Auto-next off past zero with the screen off. Confirm you hear "<step>, time's up", the notification reads "time's up", and on screen-on the timer shows a red `+mm:ss` that keeps counting. Notify again repeats the voice. Pause for 30 s, resume, and confirm the overtime continues from the same value.
- **Done from the notification:** In overtime, swipe the app away, tap Done in the notification, reopen, and confirm the next step is running.
- **In-run edits:** Tap − and + on the time chip and watch "Ends at" move by a minute. Use Rearrange to move the last step up and confirm "Next up" changes.
- **Kill restore:** Start a routine, kill the app process, reopen from launcher or notification, and confirm the active runner restores or completes correctly.
- **Reminder on time, screen locked:** Set a reminder 3 min ahead, lock the screen and leave the phone alone. It fires on time. For Doze, run `adb shell dumpsys deviceidle force-idle` after locking and confirm it still fires. Check the pending alarms with `adb shell dumpsys alarm | grep flowly`.
- **Reboot reminder:** Add an active reminder a few minutes ahead, reboot the device without opening the app, and confirm it still fires (`adb shell dumpsys alarm | grep flowly` lists it after boot).
- **Foreground controls:** Use notification Pause, Resume, Done, and Skip while the app is backgrounded.
- **Edit routine layout:** Open Morning Routine in the editor at the default and the largest system font size. Step cards are spaced, titles and notes wrap or ellipsize without clipping, and each row's menu offers Edit and Delete.
- **Delete all:** Create routines, history, reminder, and imported media, then run delete-all and confirm local data is gone. Force-stop and relaunch at once (before backgrounding): no routines come back from the snapshot.
- **Overtime nudges (+1/+5/+10):** Mute the voice, run a short step with Auto-next off, swipe the app away and turn the screen off. A heads-up "time's up" appears at zero, then nudges at +1, +5 and +10 min, and nothing after. Confirm they show in `adb shell dumpsys alarm | grep flowly`.
- **Pause stops nudges:** In overtime, tap Pause in the notification while the app is swiped away. No more nudges arrive. Done and Skip from the notification do the same. Resume from the app and confirm the remaining nudges return, and the ± time chip moves them.
- **Move to end:** In the runner's More menu, tap "Move to end" on a middle step. The next step starts, the moved step appears last in "Next up" and runs with its full duration. The item is hidden on the last step.
- **Rain sounds:** Turn on Settings → Rain sounds and start a routine from a card. Rain plays and loops without a gap. Pause, Resume, Pause, Resume quickly: it ends playing. Pause from the notification: it stops. Turn the setting off mid-run: it stops. End the run: it stops. Screen off for 5 min: it keeps playing.
- **Reorder steps:** In Edit routine with 10+ steps, drag a step by its handle (moves at once) and by long-pressing the row. Drag to the bottom edge: the list scrolls. A light haptic fires at drag start.
- **Editor safety:** Delete a step, tap Undo: it returns. Change the name, press back: "Discard changes?" appears. Double-tap Save on a new routine: only one routine is created.
- **Runner back:** On the completed summary, back leaves with no "End session?" dialog. On a reminder's start prompt, back leaves directly.
- **Import validation:** Try invalid JSON, a file larger than 2MB, unsupported schema, path traversal, and valid backup import.
- **Short version and end time:** Flag two steps "Skip on busy days", open the card's menu, and pick "Start short version…". Confirm those two start unticked. Untick one more, Start, and confirm the step count matches the ticks and "Ends at" matches now + time left. Export, import, and confirm the flags survive.
- **Owner routines:** On a fresh install, confirm Morning Routine (10 steps, 1h 22m) and Night Ritual (17 steps, 2h 50m) appear once. Relaunch and confirm there are no duplicates. Today shows 7:10–8:32 AM and 8:00–10:50 PM.
- **Backup survives uninstall:** Edit a routine, background the app, then run `adb shell bmgr backupnow com.example.flowly`, `adb uninstall com.example.flowly`, and `flutter install`. Launch and confirm the edited routines, steps, media and reminders are back, with no duplicate Morning Routine or Night Ritual. Also finish a run first (then background the app): after reinstall the routines **and** the streak/history are back. On a phone without a Google account, run `adb shell bmgr transport com.android.localtransport/.LocalTransport` first.
- **App icon:** The launcher shows the sun-over-waves icon, the themed icon works with Material You on, and a reminder shows the white glyph in the status bar.
- **TalkBack:** Navigate routine list, editor, runner, settings, import preview, and destructive dialogs with TalkBack enabled.
- **Permissions:** Fresh install on Android 13 or later, start a routine, and confirm notification permission rationale and OS prompt are understandable.

## Notes

Device and emulator availability determines whether `integration_test` can run in CI or local automation. If no Android target is available, keep the integration test code in place and record the skipped device run in the task report.
