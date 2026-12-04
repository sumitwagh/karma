# Karma — iPhone & Mac

> *Karmaṇy-evādhikāras te mā phaleṣhu kadāchana* — You have a right to your actions, never to their fruits.

A calm, native productivity app for **iPhone and Mac**: Things 3's quiet design, TickTick's depth,
and a little of Headspace's warmth. It's one multiplatform SwiftUI codebase.

| | |
|---|---|
| **Platforms** | iOS 18+ · macOS 15+ (one multiplatform target, not Catalyst) |
| **Stack** | Swift 6 · SwiftUI · SwiftData + CloudKit · WidgetKit · App Intents · ActivityKit · AuthenticationServices · EventKit · Swift Charts |
| **Icons** | SF Symbols (native), via `Icon("name")` |
| **Backend** | None. iCloud (private CloudKit database) handles sync. |

See **[DESIGN.md](DESIGN.md)** for the design brief (layout, type, spacing, colour, motion).

---

## Features

| Area | What's there |
|---|---|
| **Lists & tasks** | Inbox · Today (+ This Evening) · Upcoming · Anytime · Someday · Logbook. Custom lists with emoji/icon, colour, notes and sections. Tasks have notes, a checklist, tags, priority, date + time, reminder, urgency, and Someday. TickTick-style smart date groups (Overdue / Today / Tomorrow / Next 7 Days / Later). Natural-language quick add: `Call Sam tomorrow 9am !high #Errand`. |
| **Kanban** | Any list switches to a board. Sections become columns, and cards drag between them with a spring, haptic and highlighted drop target. Dropping into a "Done" column completes the task. |
| **Calendar** | Day (hour timeline + now line), Week and Month. Drag a task onto a day or an hour to reschedule. Optional read-only Apple Calendar events (EventKit). |
| **Eisenhower Matrix** | Four quadrants. Dragging a task rewrites its priority + urgency. |
| **Habits** | The animated habit card from the reference video (see below), weekly habits with targets, per-habit streaks, and an editor. |
| **Countdown** | A hero card plus a grid, pinning, and past events. |
| **Focus (Pomodoro)** | Focus / short / long breaks with configurable lengths, a linked task, session history, a 7-day chart, a notification on finish, and a **Live Activity + Dynamic Island** with pause/stop buttons. |
| **Widgets** | Today tasks (tap to check off), Habits (tap to check in, plus the weekly row), Focus (start/pause/stop), Countdown. Small, medium and large where they make sense. iOS Home/Lock Screen and macOS desktop/Notification Center. |
| **Sync** | Offline-first SwiftData store in the App Group, mirrored to CloudKit, with a sync status indicator (synced / syncing / offline / on this device). |
| **Onboarding & auth** | 4 illustrated screens (Lists, Habits, Focus, Sync), then **Sign in with Apple** or **Continue without account**. Success animations (<1.2s, tap to skip) for account created, onboarding complete, all habits done, and focus complete. |

### Habit card behaviour (from the video)
- Header: `Today · Wed, Nov 25 · X of N done` on the left; a flame and `12 days / Streak` on the right.
- M–S row: past days are solid green circles with a check. **Today** is an outlined pie that gains one segment per completed habit (2 of 4 = half).
- Tapping a check: the check pops in, then (220ms later) the row slides into **Done (n)** via `matchedGeometryEffect`, and the pie sweeps a new segment in.
- All done: the title becomes **All done**, the flame turns orange with a flare, the streak rolls **12 → 13**, and today's circle becomes a solid check. Unchecking reverses everything.

---

## Project layout

```
Steady.xcodeproj
Config/                 entitlements + Info.plist fragments
Shared/                 compiled into BOTH the app and the widget extension
  DesignSystem/         Theme (colour, spacing, type, motion), Icon, shared shapes
  Models/               SwiftData models (CloudKit-compatible)
  Persistence/          App Group store + ModelContainer factory
  Logic/                HabitMath, DateGroup
  Focus/                FocusSnapshot/FocusStore (App Group), Live Activity bridge
  Intents/              App Intents used by widgets + Live Activity
Steady/                 the app (iOS + macOS)
  App/                  @main, AppModel, seed data
  Shell/                RootView, MacShell (3-pane), PhoneShell (custom tab bar)
  Components/           Checkbox, pills, headers, empty states, celebration overlay
  Features/             Tasks · Kanban · Calendar · Matrix · Habits · Countdown · Focus · Onboarding · Settings
  Sync/                 SyncMonitor (NWPathMonitor + CloudKit events)
SteadyWidgets/          widget extension (widgets + Live Activity)
```

Architecture: **MVVM-lite**. Views read SwiftData through `@Query`. Cross-cutting state lives in small
`@Observable @MainActor` models (`AppModel`, `FocusEngine`, `SyncMonitor`, `AuthService`). Pure
logic (`TaskQueries`, `HabitMath`, `FocusStore`) has no UI dependencies.

---

## Setup

1. Open `Steady.xcodeproj` in Xcode 16 or later. Swift Package Manager fetches Phosphor automatically.
2. Select the **Steady** scheme, then an iPhone simulator or **My Mac**, and run.
   Sample data is seeded on first launch.

### Signing & capabilities
The project is set to team `D69S8L2V46` with automatic signing and these identifiers:

| Thing | Identifier |
|---|---|
| App bundle ID | `com.sumitwagh.steady` |
| Widget bundle ID | `com.sumitwagh.steady.widgets` |
| App Group | `group.com.sumitwagh.steady` |
| iCloud container | `iCloud.com.sumitwagh.steady` |

Capabilities in `Config/Steady.entitlements`: iCloud (CloudKit), Push Notifications (CloudKit
silent pushes), App Groups, Sign in with Apple, Calendars (macOS sandbox). The widget only needs
App Groups. App Sandbox and Hardened Runtime are on for macOS via build settings.

### iCloud / CloudKit container
1. In **Signing & Capabilities → iCloud**, make sure `iCloud.com.sumitwagh.steady` is ticked.
   Xcode creates it the first time with automatic signing.
2. Run once on a device or simulator signed into iCloud. SwiftData creates the CloudKit schema
   automatically in the **Development** environment.
3. Before shipping, open the [CloudKit Console](https://icloud.developer.apple.com) and use
   **Deploy Schema Changes** to push the schema to Production.
4. Models follow CloudKit's rules: every property has a default, all relationships are optional
   with inverses, and there are no unique constraints.

### If you're on a free (Personal Team) account
iCloud, Push and Sign in with Apple need a paid membership. To run locally anyway, delete those
three keys from `Config/Steady.entitlements`. The app detects that CloudKit isn't available and runs
fully offline (the sync indicator shows "On this device").

### Live Activity
`NSSupportsLiveActivities` is set for iOS. Start a focus session, then lock the simulator or device
(⌘L) to see it. On iPhone 14 Pro and later the Dynamic Island shows the timer.

### Widgets
Run the app once, then add the widgets from the Home Screen (iOS) or **Edit Widgets** (macOS).
Widgets read the same SwiftData store through the App Group, and their buttons run App Intents.

---

## Notes and trade-offs
- **Seed data and multiple devices:** sample data is seeded once per device when the store is empty.
  On a second device that syncs, use **Settings → Delete all data** or skip seeding if you see
  duplicates.
- **Widget → app refresh:** changes made from a widget are saved to the shared store. The app picks
  them up the next time its views refresh.
- **Conflicts:** CloudKit mirroring resolves conflicts per field, last writer wins. `modifiedAt` is
  stamped on every task edit so a future merge policy can compare.
- Motion follows Emil Kowalski's principles (see DESIGN.md §6). Every animation goes through
  `Motion`/`withMotion`, which switches to a cross-fade under Reduce Motion.


---

## What's new in Karma

- **Brand**: KARMA mark (open ring + saffron point), new app icon, onboarding page with the Gita shloka.
- **Task priority**: High / Medium / Low / None with a TickTick-style four-flag picker, in quick add, task detail, rows and sorting.
- **Habit goals**: description, daily / specific days / weekly frequency, “achieve it all” or an amount per day (e.g. 8 glasses), start date, optional end date, goal days (7/21/30/66/100/365/forever), progress and achievement status.
- **Streaks & milestones**: schedule-aware current and longest streaks, milestone badges (3 → 1000 days), celebrations for milestones and achieved goals.
- **Statistics**: Overview / Tasks / Habits / Focus with Karma score curve, completion curve & rate, habit consistency, 12-week heatmap, focus minutes, insights.
- **Settings**: sectioned settings (sidebar on Mac, grouped list on iPhone) with sound effects and celebrations toggles, appearance, task/habit/focus preferences, sync, data and About.
- **Polish**: calendar title always single-line, adaptive headers, consistent spacing.

> Internal target/folder names are still `Steady` and bundle IDs are unchanged (`com.sumitwagh.steady`, `group.com.sumitwagh.steady`, `iCloud.com.sumitwagh.steady`) so existing data and iCloud sync keep working.
