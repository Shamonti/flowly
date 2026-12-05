# Executive Summary  
This SRS outlines the Flowly MVP: a Flutter Android app that replicates the core **timed routine** experience of Routinery/FlowStack while allowing unlimited local routines and steps. The MVP is a local-only product with step-by-step timers, foreground-service-backed background execution, scheduling reminders, local history, JSON import/export, and a minimal light/dark UI. Cloud sync, user accounts, in-app purchases, and analytics are explicitly deferred. Key technical choices for the shipped MVP are Flutter, Riverpod, encrypted Hive storage, `flutter_secure_storage` for the Hive key, `flutter_foreground_task` for active timers, `workmanager` plus local notifications for reminders, and validated JSON import. Nonfunctional requirements cover performance, battery, security, privacy, accessibility, and manual Android reliability checks.

## 1. Purpose and Scope  
The app’s **purpose** is to help users structure daily routines into timed steps. Each routine is a sequence of tasks (e.g. “Wake up”, “Brush teeth”, etc.), each with a countdown timer, similar to Routinery or FlowStack. Users can create *unlimited* routines and steps, customizing titles, durations, notes, optional voice guidance, and images for each step. The MVP runs on Android and works fully offline, storing all data locally on the device. Target users are general Android users who want a guided morning/evening routine or time-blocked tasks, especially those who benefit from a structured timer sequence (e.g. users with focus or ADHD challenges).  

- **Assumptions:** Local-first design (all core features work without internet). No cloud sync, authentication, analytics, or in-app purchases in the MVP. Android-only (iOS out-of-scope now).  

## 2. Key Features (Functional Requirements)  
The app will implement the following core functionality:

- **Unlimited routines and steps:** Unlike free-tier limits in some apps, users can create unlimited routines, each with any number of ordered steps.  
- **Step-level timers:** Each step has its own countdown timer. When a step finishes (or is skipped), the app automatically advances to the next step. (An *auto mode* can run the routine hands-free, akin to FlowStack’s feature.)  
- **Step customization:** For each step, users can set a **title**, **duration** (in seconds/minutes), optional **notes** or instructions, optional **audio guidance** (text-to-speech or recorded voice), and an optional **image**. (E.g. user can attach a photo or voice note to a step.)  
- **Controls:** During a routine run, user can **Start**, **Pause/Resume**, **Skip** the current step, **Reset** the routine, or **Mark step done** manually. (FlowStack supports pausing/skipping mid-session.)  
- **Breaks:** Optionally, after a step the app may insert a short break (like a Pomodoro break) before the next step. (FlowStack offers a break task mid-session.)  
- **Notifications & background execution:** The app must display notifications (and optionally speak voice prompts) when a step starts/ends, so users can follow along even if the app is in the background or the screen is locked. It should continue timers when the device sleeps (using a **Foreground Service** for active routines, plus Android **WorkManager** or AlarmManager for scheduled reminders).  
- **Templates and import/export:** Users can save routines as **templates** and share or export them. For example, export a routine to a JSON or shareable format (FlowStack even shares as an image). The app will support importing routines from JSON or a shared file.  
- **Scheduling & reminders:** Users can schedule routines to start at specific times or intervals (e.g. “Morning routine at 7 AM daily”). The app will send a reminder/notification at the scheduled time to start the routine (this uses WorkManager/Android AlarmManager to trigger notifications).  
- **History & analytics:** Track usage history. For each completed routine (with date/time and actual durations), log it to show streaks, charts, and total time spent. Provide analytics (e.g. “You did Morning Routine 20 days in a row”).  
- **Accounts, cloud sync, analytics, and in-app purchases:** Deferred until after the MVP. The shipped app does not create accounts, call Firebase/Supabase, collect analytics, or expose purchase flows.  
- **UI Style:** The UI will be minimal and sober (inspired by FlowStack’s simple design). Support both **light and dark modes**. Suggested palette: e.g. light mode (white background, dark gray text, blue accent), dark mode (dark gray background, light gray text, teal accent). The interface avoids clutter and uses clear typography.  

_Table 1: Core Features vs References_  

| Feature                   | Description                                                          | Example Source            |
|---------------------------|----------------------------------------------------------------------|---------------------------|
| Step-by-step timers       | Each routine step has its own countdown, auto-advance to next.       | FlowStack, Routinery |
| Unlimited routines/steps  | No free-tier limit on number of routines or number of steps.         | (New requirement)         |
| Start/Pause/Skip/Reset    | Controls to pause, resume, skip current step, or reset the routine.  | FlowStack     |
| Break tasks               | Optionally insert break tasks mid-routine (e.g. Pomodoro break).     | FlowStack   |
| Per-step customization    | Title, duration, notes, optional voice (TTS or recording), image.    | FlowStack app UI, Routinery reviews |
| Templates & import/export | Save routines as reusable templates; export/import routines (JSON or shareable). | FlowStack image share (inspiration) |
| Reminders & Scheduling    | Schedule routines (e.g. daily), get notification prompts to start.   | Routinery scheduling (reminders) |
| History & Analytics       | Log completed routines, show streaks/charts of progress.             | Routinery “goal tracker” |
| Accounts, Sync, Analytics, IAP | Deferred beyond the local-only MVP. No account, backend, telemetry, or purchase flow ships now. | (Future work) |
| UI (Dark/Light, minimalist)| Minimal layout, calm color scheme, text > icons.                   | FlowStack style     |

## 3. User Flows and UI Wireframes  
**3.1 Main Flows:** We break down key user flows:

- **Routine Management:** *Create* a routine: User taps “+ New Routine”, enters a name, and adds steps. For each step: enter title, pick duration, add optional note/audio/image. Steps can be reordered by drag/drop. *Edit/Delete* routine: From routine list or detail, user can rename, add/delete steps, or delete the entire routine (with confirmation).  
- **Run Routine:** User selects a routine and taps “Start”. The app shows the first step’s title and a running timer. Controls: Pause/Resume, Skip Step, Reset Routine, or Mark Step Done. When a step completes (timer hits 0), the app either auto-advances to the next step (auto-mode) or waits for the user to tap “Next”. Audio cues or notifications announce the transition. On completing last step, the routine ends and logs the session in history.  
- **During Routine:** While running, user can skip to next step (which stops current timer) or pause mid-step. A “More” menu allows: Restart Current Step (reset its timer), Take a Break (pause current and insert a short break step), or Move Step to End (reorder on-the-fly).  
- **Scheduling:** In routine settings, user can “Schedule” the routine: pick a time (and recurrence rule). The app registers a background task so that at that time a local notification fires (“Time for Morning Routine”). Tapping it opens the app to a start prompt; the routine does not auto-start without user confirmation.  
- **Import/Export:** User can share a routine: export as a JSON file (or shareable link) or save as image (per FlowStack). To import, user selects a JSON file, which the app parses into a routine.  
- **Account/Sync:** Deferred. The MVP has no login screen, OAuth provider, cloud backend, device-to-device sync, or conflict-resolution UI.  
- **Analytics/History:** There is a “History” tab showing recent completed sessions (date/time, routine name, actual time taken). Charts (bar graph) show streaks or total minutes.  

**3.2 Wireframes:** Below are simplified sketches of key screens (ASCII diagrams). 

```
Screen: Routine List
+-------------------------------------+
| >> Morning Routine   5 tasks        |
| >> Evening Routine   3 tasks        |
| + Create New Routine                |
+-------------------------------------+
(Hamburger menu: Settings, History, Account)
```

```
Screen: Edit Routine "Morning Routine"
+-------------------------------------+
| Routine: Morning Routine [Delete]    |
| Steps:                              |
|  1. Wake Up       [00:05:00] [📝]  (Reorder handle) |
|  2. Drink Water   [00:02:00] [🎤]  (Audio icon)   |
|  3. Stretch       [00:05:00] [🖼]  (Image icon)   |
|  ...                                 |
| + Add New Step                       |
| [Save]                               |
+-------------------------------------+
```

```
Screen: Run Routine (Timer)
+-------------------------------------+
| Morning Routine                    X |
| Current Step: "Wake Up"              |
|  [Image or Illustration]            |
|  Timer: 02:34 / 05:00 ⏰              |
|                                     |
| [Pause]  [Next Step]   [Reset]       |
|                                     |
| More: [Restart Step] [Take Break] [Skip] |
+-------------------------------------+
```

```
Screen: Schedule Routine
+-------------------------------------+
| Schedule "Morning Routine":         |
| - Time: 07:00 AM                    |
| - Repeat: Daily                     |
| - Notification: ON [bell icon]      |
| [Save]                              |
+-------------------------------------+
```

```
Screen: Account / Sync (Deferred)
+-------------------------------------+
| [App Logo]                          |
| Cloud sync is not in this MVP       |
| Local backup: Export / Import JSON  |
| [Open Settings]                     |
+-------------------------------------+
```

These wireframes illustrate the minimalist layout. Color usage would be restrained: e.g. dark gray text on white (light mode) or white on dark gray (dark mode), with one accent (e.g. blue button highlights).

## 4. Data Model and Storage  

### 4.1 Data Entities and Relationships  
Core data entities include:
- **Routine:** fields: `id`, `name`, `color`/icon, `created_at`, `updated_at`, `is_template`. Each routine links to many Steps and optional Schedules.  
- **Step:** fields: `id`, `routine_id`, `order` (integer), `title`, `duration_secs`, `notes` (text), `audio_path` (local URI), `image_path`, `created_at`.  
- **Schedule:** fields: `id`, `routine_id`, `time_of_day`, `repeat_pattern` (daily/weekdays/weekends), `active_flag`.  
- **HistoryEntry:** logs of completed routines. Fields: `id`, `routine_id`, `started_at`, `ended_at`, `steps_completed`, `total_time_secs`.  
- **Template:** Represented by `Routine.is_template`; no separate table is required for the MVP.

Relationships (Mermaid ER diagram):

```mermaid
erDiagram
    ROUTINE ||--o{ STEP : contains
    ROUTINE ||--o{ SCHEDULE : schedules
    ROUTINE ||--o{ HISTORY : logs
```

*Figure: Data model, one-to-many between Routine and Step, Routine and Schedule, etc.*  

### 4.2 Storage Choices  
We recommend a local database for offline persistence. Options:

| Option                | Data Model         | Pros                                              | Cons                                          |
|-----------------------|--------------------|---------------------------------------------------|-----------------------------------------------|
| **sqflite (SQLite)**  | Relational SQL     | Mature, ACID, powerful queries, wide support.     | Slower writes (Disk I/O), requires SQL schema, no built-in encryption.    |
| **Hive**              | NoSQL (key-value)  | Very fast, pure Dart, lightweight, built for Flutter. AES-256 encryption built-in. | No relational joins (need manual linking), requires type adapters, larger memory use if many boxes. |
| **Sembast**           | NoSQL (document)   | Simple JSON-based store, easy backup/export.      | Slower than Hive, no native transactions, limited community.           |
| **Drift (Moor)**      | Relational (ORM)   | High-level Dart ORM over SQLite, safer queries.   | More complexity, heavier runtime, also uses SQLite under hood. |

**Rationale:** *Hive* is a strong candidate for Flutter: it’s blazing-fast (benchmarks show Hive greatly outperforms SQLite writes) and supports encryption. It allows storing Dart objects (with adapters) and is optimized for Flutter use. If relational queries become complex, one might use *Drift* or *SQLite* (via `sqflite`). For simplicity and performance, we assume **Hive** (with encryption for privacy). Alternatively, *SQLite* could be used if complex queries are needed (with the `sqflite` plugin).  

A local DB schema will mirror the data model above. Routines and Steps can be stored in separate boxes/tables. All data is persisted locally (e.g. when app exits or device restarts).  

### 4.3 Sync Model and Conflict Resolution  
Cloud sync is deferred. The MVP uses device-local encrypted Hive boxes and JSON backup/restore. If sync is added later, it needs a new product and security review covering account identity, remote encryption, conflict handling, deletion semantics, and data export.

**Backup/Export:** Users can export routines/history as JSON (for backup or transfer). CSV export may be provided for history. JSON import allows sharing routines.  

## 5. System Architecture  

### 5.1 Flutter App Layers  
The app will follow a layered architecture:
- **UI Layer (Widgets):** Flutter screens and components (as sketched above).  
- **State Management:** Handle app state (current routines, steps, running timer state) using a state management library. Options include *Provider*, *Riverpod*, or *BLoC*.  
- **Repositories/Services:** Abstract data access and platform work. `RoutineRepository`, `StepRepository`, `ScheduleRepository`, `HistoryRepository`, and `SessionRepository` talk to Hive. Services cover reminders, foreground timer notifications, import/export, validation, and delete-all.  
- **Data Layer:** Encrypted Hive boxes stored on the device.

Mermaid component diagram:

```mermaid
flowchart LR
    UI[Flutter UI] --> State{State Mgmt (Riverpod/Provider)}
    State --> Repo[Data Repository]
    Repo --> LocalDB[Encrypted Hive Boxes]
    Repo --> BG[WorkManager Reminder Tasks]
    Repo --> Notif[Notification Handler]
    State --> ImportExport[Validated JSON Import/Export]
```

*Figure: App architecture. UI and Riverpod state communicate with repositories and services for local storage, background tasks, notifications, and validated backup files.*  

**State Management:** We recommend using *Riverpod* (or *Provider*) for simplicity and testability. *Riverpod* is modern and avoids context issues. *BLoC* is also possible but more boilerplate. Below is a comparison:

| Option          | Pros                           | Cons                           |
|-----------------|--------------------------------|--------------------------------|
| **Provider**    | Simple, built-in in Flutter, good for smaller apps. | Less structured for large apps, manual for complex cases. |
| **Riverpod**    | Modern, compile-safe, test-friendly, no BuildContext needed. | Newer (but widely adopted), learning curve if not used before. |
| **BLoC (Cubit)**| Clear separation of events/state, good for large apps. | More boilerplate, can be overkill if app is small/medium. |
| **GetX/MVVM**   | Full solution (state+DI+routing), very concise. | Overkill, not as "standard", can encourage spaghetti if misused. |

Given a small team, *Riverpod* is a balanced choice (handles complex state reactively, easy to mock in tests).

### 5.2 Background Tasks and Notifications  
- **Foreground Service:** When a routine is actively running (timer started), we will start an Android Foreground Service to keep the CPU awake and show a persistent notification (so timers won’t pause if app is backgrounded or screen off). Flutter plugins like [flutter_foreground_task] or writing platform channels can achieve this. The service will update the notification each second or minute with the current step and time remaining.  
- **WorkManager/AlarmManager:** For scheduled routines and reminders, use WorkManager (Android Jetpack) which guarantees execution even after reboots. A `OneTimeWorkRequest` can schedule a local notification at the given time-of-day. WorkManager is suitable for deferrable tasks (like “show reminder at 7:00 AM daily”).  
- **Notifications:** Use `flutter_local_notifications` plugin for local notifications. Ensure Android channels and handling of notification actions (like “Start Routine now”). As FlowStack notes, if phone is locked, notifications will alert next step.  
- **Audio:** For voice prompts, either pre-recorded clips per step or Text-to-Speech (TTS) can be used. Flutter’s `flutter_tts` plugin allows speaking the step title or a custom message when a step starts/ends. This is optional but helpful (Routinery users liked voice reading tasks).  

### 5.3 Example Workflow Diagram  
Below is an abstract flow of a routine run:

```mermaid
sequenceDiagram
    participant User
    participant UI
    participant State
    participant Service
    participant LocalDB

    User->>UI: taps Start Routine
    UI->>State: startTimer()
    State->>Service: start Foreground Service with timer
    Service->>LocalDB: (optionally log session start)
    Service->>UI: update remaining time each sec
    User->>UI: taps Pause
    UI->>Service: pause Timer
    ...
    Service->>UI: Notify step end (update UI, vibrate, TTS)
    State->>Service: advance to next step (loop)
    On final step end:
    Service->>LocalDB: save HistoryEntry
    UI->>State: show completion message
```

## 6. APIs and Integrations  

### 6.1 Cloud Backend Choices  
Cloud APIs are deferred. The MVP ships with no network backend, no login, no remote sync, no analytics SDK, and no purchase SDK. The table below is retained only as future research for a later phase:

| Backend       | Type                   | Offline Support | Auth | Push/Notif | Pricing*         |
|---------------|------------------------|-----------------|------|------------|------------------|
| **Firebase**  | BaaS (NoSQL Firestore) | Built-in offline cache (Firestore) | Firebase Auth (email/OAuth) | FCM for push notifications; Analytics & Crashlytics built-in. | Free tier generous; pay as you go (Firestore priced per document read/write, hosting, etc.). |
| **Supabase**  | Open-source Postgres   | New real-time + offline support (slow queries) | Supabase Auth | External push (FCM) via custom API | Free tier; open source, pay for hosted DB usage. |
| **Custom REST** | Self-hosted (e.g. Node, Django) | No (or manual caching) | Any (OAuth, JWT)  | Integrate FCM manually for notifications | More dev effort; fully customizable; can use PostgreSQL. |
| **AWS Amplify** | BaaS (DynamoDB)      | Built-in offline (Cognito + DataStore) | Cognito | SNS for push | Complex pricing, steeper learning. |

*Pricing notes: All have free tiers; beyond that, costs vary.

- **MVP decision:** Do not integrate Firebase, Supabase, custom REST, AWS Amplify, analytics, or remote crash collection. Local JSON import/export is the backup mechanism.

### 6.2 Authentication  
Authentication is deferred. The MVP has no user accounts, password storage, OAuth tokens, or account deletion flow.

### 6.3 Push & Notifications  
- Use local notifications triggered by WorkManager for reminders.
- Use a foreground service notification with Pause/Skip controls while a routine is active.
- Do not integrate Firebase Cloud Messaging or analytics in the MVP.

### 6.4 In-App Purchases (optional)  
In-app purchases are deferred. The MVP ships with all local features free and no Google Play Billing dependency.

### 6.5 Localization  
Design the app for internationalization. Use Flutter’s `intl` or similar so text can be easily translated. Support RTL languages if possible. FlowStack already offers 18 languages, but MVP can start with English, leaving placeholders for others.  

## 7. Nonfunctional Requirements  

- **Performance:** App should launch quickly (<2s cold start). Listing or editing routines should be responsive (<100ms for UI transitions). Use lazy loading if lists are long. Avoid jank: update timers on a 1s tick without blocking UI.  
- **Battery:** Timers and background tasks must be power-efficient. Use **Foreground Service** rather than busy-wait loops. Ensure Doze mode compliance (WorkManager helps with scheduling under power constraints). Limit wake-lock usage; when routine idle, the screen can turn off.  
- **Offline Reliability:** All core features must work offline. Local DB operations should handle I/O failures gracefully and avoid data loss.  
- **Security:** Encrypt local Hive boxes with AES. Store the Hive key in `flutter_secure_storage`. Validate all import JSON before writing. Keep media under app documents `media/{uuid}.ext`, reject path traversal, cap import size at 2MB, and avoid PII in release logs.  
- **Privacy:** Collect no cloud account data or analytics in the MVP. Provide delete-all for local routines, steps, reminders, history, sessions, and imported media. Ask only for required Android notification and foreground-service permissions.  
- **Accessibility:** Ensure UI is accessible: large fonts, high contrast, and screen-reader friendly (Flutter’s semantics, `accessibilityLabel`). Use icons with text labels. Support system font sizes. Ensure color contrast meets WCAG guidelines. Provide optional vibration or sound cues.  
- **Scalability:** Local storage should handle large routine lists without UI jank. Cloud scalability is out of scope until sync is approved.  
- **Maintainability:** Code should have clear architecture and tests (see next section).  

## 8. Testing Strategy  

A thorough test plan includes:

- **Unit tests:** Cover core logic (e.g. timer countdown, step skip, data models, conflict resolution logic). Use Flutter’s `test` package. Test data serialization (JSON import/export).  
- **Widget tests:** For UI components (e.g. Routine list widget, Step item widget). Ensure UI renders with various data, and interactions (tapping “Start” goes to timer screen).  
- **Integration tests:** Simulate user flows end-to-end. Flutter’s `integration_test` or a tool like Appium. Test creating/editing a routine, running a routine to completion, scheduling, and so on.  
- **End-to-End (E2E):** Test on real devices or emulators for stability (especially background/notification behavior). Use Firebase Test Lab or Bitrise for device testing.  
- **Performance tests:** Profile startup time, memory usage, and frame rendering (using Flutter DevTools). Set targets (e.g. 60fps UI).  
- **Battery tests:** (Tricky to automate) Manually check power consumption when running long routines vs baseline. Possibly use Android Profiler. Ensure no CPU spikes.  
- **Security tests:** If sync is implemented, pen-test data access (ensure no unauthorized access).  
- **Accessibility tests:** Use screen reader (TalkBack) to navigate app. Check color contrast (tools like Accessibility Insights).  

Continuous Integration (CI) pipelines should run unit/widget tests on every commit (e.g. GitHub Actions or Bitrise). Also automate builds and linting.  

## 9. Development Roadmap (Estimates)  

We assume a small team (1 to 3 developers) working full-time. Development can follow Agile sprints (2 weeks each). A rough milestone plan (MVP in about 10 to 12 weeks):

```mermaid
gantt
    title Development Roadmap (~12 weeks)
    dateFormat  YYYY-MM-DD
    section Project Setup & Design
    Setup Flutter project & architecture       :done,   2026-11-01, 1w
    UI/UX design & wireframes                 :done,   2026-11-08, 1w
    section Core Functionality
    Routine CRUD + local DB (1 dev, 2w)       :active, 2026-11-15, 2w
    Step editor & timers (2w)                 :       2026-11-29, 2w
    Run session UI & controls (1.5w)          :       2026-12-13, 1.5w
    section Extended Features
    Scheduling & notifications (1w)           :       2026-12-27, 1w
    Import/Export routines (1w)               :       2027-01-03, 1w
    section Deferred Beyond MVP
    Auth and cloud sync review               :       2027-01-10, 3w
    Analytics and IAP decision               :       2027-01-31, 1.5w
    section Polishing & Release
    Testing & bug-fixing (ongoing)            :crit, 2027-02-14, 2w
    App store preparation & launch (1w)       :crit, 2027-02-28, 1w
```

*Figure: Gantt chart of development phases (weeks in calendar).*

**Effort Estimates:** Each bullet is developer-weeks (DW). For example, Routine CRUD plus DB is about 2 DW. Total initial MVP is about 8 to 10 DW. Cloud sync, authentication, analytics, and IAP require separate planning and are not part of the shipped MVP.  

**CI/CD:** Use GitHub Actions or Bitrise for continuous integration: on push, run tests, lint, then build debug/release APK. For deployment, use Fastlane or Codemagic to publish to Google Play (beta track, then production).

## 10. Deliverables  

1. **Software Requirements Specification (SRS):** This document, detailing features, use cases, data models, architecture, etc.  
2. **ER Diagram:** See section 5.2 (Mermaid code above) for entity relationships.  
3. **Architecture Diagram:** See section 5.1 (Mermaid flowchart).  
4. **UI Mockups:** Provided as ASCII wireframes above. (High-fidelity mockups can be created in Figma based on these sketches.)  
5. **API Specification:** Not applicable for the MVP because no backend ships. A future sync phase should define its remote API or Firestore structure before implementation.  
6. **Test Plan:** Outline in section 8, including unit/widget/integration tests, performance and battery checks.  
7. **Deployment/Release Checklist:** Build passes all tests, versioning updated, signing key ready, screenshots and descriptions for store, privacy policy, thorough QA on devices, then submit to Play Store.  

## 11. Comparison Tables  

**Table 2: Local Storage Options** (see section 4.2 above).  
**Table 3: State Management** (see section 5.1 above).  
**Table 4: Background Execution**:  

| Method                | Use Case                                | Pros/Cons                            |
|-----------------------|-----------------------------------------|--------------------------------------|
| **Foreground Service**| Running active timer when app backgrounded | Reliable timer, user aware (persistent notif) but consumes battery if screen awake. |
| **WorkManager**       | Scheduling reminders/alarms              | Survives reboot, works with Doze, but not for real-time timer. |
| **AlarmManager**      | Alternative scheduling (exact time tasks) | Precise timing possible, but more low-level and replaced by WorkManager. |
| **Background Isolate**| Dart isolate for async work             | Limited (cannot run for long periods on Android without service). |

**Table 5: Cloud Backend Options** (see section 6.1 above, deferred research only).  

Each approach has trade-offs if cloud sync is approved later. None is part of the MVP.

---

**Sources:** We reviewed Routinery’s official app description and FlowStack’s documentation to extract key features (timed steps, user flows). Android’s WorkManager guides informed background task design. Hive storage docs provided insight on local DB choices. Flutter and Android API references (not cited here) support the technical choices. All essential features and design decisions were backed by these primary sources and current best practices in Flutter app development.