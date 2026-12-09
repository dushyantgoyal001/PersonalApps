# Habits

A minimalist habit tracker. SwiftUI, one codebase for **iPhone (iOS 17)** and **Mac (macOS 14)**.
Dark mode only. No notifications. No accounts. Data stays on the user's devices and syncs through an iCloud Drive folder.

This file is written for the next Claude session. Read it first.

## Who and what

- Owner: a single user, using it for personal habits. Not on the App Store.
- Free Apple account (Personal Team `7FMH4D5K3D`). Bundle id `com.dushyant.habits`, widget `com.dushyant.habits.widget`.
- The iPhone build **expires after 7 days** (free account). Re-install fixes it. Installing over the old app keeps the data. Never delete the app first.
- The user wants plain, short answers. No jargon.
- Project plan/spec page (older, still says "Hide done"): `../plan.html`.

## Features (all built)

- **Today**: habits grouped Daily / Weekly / Monthly. Tap the circle to tick. Done habits sink to the bottom with a click sound. Toast with Undo and an attendance line ("On track" / "Lagging"). Week strip for today and yesterday. "Day complete" screen when all daily habits are done.
- **Habit types**: daily, weekly, monthly. Goal count per period (for example 4 strength sessions a week).
- **Streaks**: flame badge. Blue (ice) flame when the latest finished period was saved by an exception.
- **Exceptions**: skip a period without breaking the streak, limited per month per habit.
- **Pause / resume** a habit. Paused periods do not count against you.
- **Archive / unarchive**. Archived habits keep history.
- **Attendance %**: window of 30 days / 12 weeks / 6 months. Exceptions and paused periods are left out. The open period never counts against you.
- **Stats tab**: attendance and complete-days calendar. **Mac only: Analysis** (Year, Compare, Weekdays).
- **Habit detail**: history grid.
- **Widgets** (iPhone and Mac): small, medium, large. iPhone lock screen circular gauge and inline. Interactive tick through an App Intent.
- **Siri / Shortcuts**: App Intents in `Intents.swift`.
- **App lock**: Face ID / Touch ID via LocalAuthentication.
- **Backup / Restore** (JSON), **Export CSV**, **Export for AI** (Mac).
- **Starter habits**: 14 habits, added once on an empty database, or from Settings → Add my habits.
- **Sync** between iPhone and Mac (see below).

## Starter habits (the user's starting point)

Daily: Deep work, 90 min · No phone, first 60 min · Write top 3 priorities · Track calories and protein · Walk 8,000 steps · Guitar practice, 20 min · Read 10 pages · Stretch, 10 min · Screens off 10:30, in bed 11:00
Weekly: Strength training (goal 4) · Timed coding contest or mock interview · Call family (goal 2) · Sunday review, 30 min
Monthly: Financial audit

Removed on request: "Log daily expenses", "Read 1 engineering blog or case study". They are listed in `StarterHabits.retired` and deleted only if they have no history.
Starter habits get a **fixed id from the name** (`StarterHabits.id(for:)`), so two devices never make copies of them.

## Project layout

```
Habits/
  project.yml                 XcodeGen spec. Source of truth for the Xcode project.
  Habits.xcodeproj            Generated. Run `xcodegen generate` after editing project.yml.
  Habits.entitlements         iOS: app group group.com.dushyant.habits
  Habits-mac.entitlements     macOS: sandbox, user-selected files read-write, app group 7FMH4D5K3D.com.dushyant.habits
  Icon/                       icon-ios.svg, icon-mac.svg (flame only, orange #ff6a2b on #0a0a0b)
  Sources/                    App code (iOS + macOS)
  WidgetExt/                  Widget extension + its entitlements
  Tests/                      EngineTests.swift (incl. AttendanceTests), ActionsTests.swift
```

Key source files:

| File | Job |
|---|---|
| `Engine.swift` | Pure rules: periods, status, streaks, exceptions, attendance, day-complete. Works on `HabitSnapshot`, no database. |
| `Models.swift` | SwiftData models: `Habit`, `CheckIn`, `ExceptionMark`, `Pause`. Also `SyncTombstones`. |
| `Actions.swift` | All writes: tap, setCount, exceptions, pause/resume, delete. Reloads widgets on save. |
| `AppData.swift` | App group, shared store (`habits.store`), migration, `-demo` in-memory mode. |
| `Sync.swift` | iCloud Drive folder sync (`SyncFile`, `SyncService`). App target only. |
| `StarterHabits.swift` | Starter list, fixed ids, `setUpOnce`, `retired`. |
| `TodayView.swift`, `StatsView.swift`, `AnalysisView.swift`, `HabitDetailView.swift`, `HabitsListView.swift`, `AddEditHabitView.swift`, `ExceptionView.swift`, `PauseView.swift`, `SettingsView.swift`, `RootView.swift` | Screens. |
| `Backup.swift`, `AIExport.swift`, `AppLock.swift`, `Intents.swift`, `TodaySummary.swift`, `Theme.swift` | Support. |
| `WidgetExt/HabitsWidget.swift` | Widget, timeline provider, `ToggleHabitWidgetIntent`. |

### Important target rules

- `Actions.swift` and `Models.swift` are compiled into **three** targets: app, `HabitsWidget`, `HabitsTests`. Anything they reference (for example `SyncTombstones`) must live in a file that all three compile. That is why `SyncTombstones` is in `Models.swift`.
- `Sync.swift` is in the app only. Do not reference `SyncService` from `Actions.swift` or `Models.swift`.
- Widget sources are listed by hand in `project.yml`. New shared files must be added there and to `HabitsTests` if needed.

## Data model rules

- One shared SwiftData store in the app group container: `habits.store`. The first launch copies the old `default.store` (and -wal/-shm) there. Old files are kept as a spare.
- **Soft delete** so sync can tell "deleted" from "never seen":
  - A check-in set back to 0 stays as a record with `count = 0`. Use `habit.liveCheckIns` (count > 0).
  - Exceptions and pauses get `removed = true`. Use `liveExceptions` and `livePauses`.
  - `snapshot()`, Backup, StarterHabits and the detail view already use the live accessors. **Always use `live*` when reading, never the raw arrays**, except in `Sync.swift`.
- Every record has `updatedAt`. Editing a habit must call `habit.touch()`.
- Deleting a habit records a tombstone (`SyncTombstones.record(id)`, stored in UserDefaults). Restore from a backup tombstones the habits it replaces.

## Sync design

- The user picks one folder in iCloud Drive (named `Habits sync`, at the top of iCloud Drive) on both devices. The app keeps a security-scoped bookmark.
- Each device writes its own file: `habits-sync-mac-<id>.json` or `habits-sync-iphone-<id>.json`. It reads the other devices' files. No server, no account.
- Merge, record by record, **newest `updatedAt` wins**. Keys: habit id; check-in by date; exception by date; pause by start date.
- Same habit made on both devices (same name and type, different ids): both sides keep the **smaller UUID**.
- Tombstones apply when `tombstone date >= habit.updatedAt`.
- File access goes through `NSFileCoordinator`. Files not downloaded yet show as `.name.icloud`. The code asks iCloud to download them and says "Waiting for iCloud".
- Triggers: app launch (RootView `.task`), scene change in `HabitsApp` (leaving the app, or becoming active when sync is on), and Settings → Sync now.
- Not instant. Verified working: both devices wrote same-size files and the user confirmed both synced.
- **Not done**: a unit test for the merge (`Sync.swift` is not in the test target). Good next task: move the merge into a file the test target compiles, then test it.

## Build, test, install

Run from `~/Desktop/habit-tracker/Habits`. After any `project.yml` change run `xcodegen generate`.

Tests (29 should pass):
```
xcodebuild -project Habits.xcodeproj -scheme HabitsTests -destination 'platform=macOS' -derivedDataPath /tmp/habits-t CODE_SIGN_IDENTITY=- test
```

Mac build and install:
```
xcodebuild -project Habits.xcodeproj -scheme Habits -destination 'platform=macOS' -derivedDataPath /tmp/habits-mac -allowProvisioningUpdates build
pkill -x Habits; rm -rf /Applications/Habits.app
cp -R /tmp/habits-mac/Build/Products/Debug/Habits.app /Applications/ && open /Applications/Habits.app
```

iPhone build and install (device id `00008110-00042D09143A201E`; phone must be connected, **unlocked**, Developer Mode on):
```
xcodebuild -project Habits.xcodeproj -scheme Habits -destination 'id=00008110-00042D09143A201E' -derivedDataPath /tmp/habits-dev -allowProvisioningUpdates build
xcrun devicectl device install app --device 00008110-00042D09143A201E /tmp/habits-dev/Build/Products/Debug-iphoneos/Habits.app
xcrun devicectl device process launch --device 00008110-00042D09143A201E com.dushyant.habits
```
Launch fails with "Locked" if the phone is locked. The install itself still works.

Simulator build check: `-destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/habits-dd`.

Demo data for screenshots: launch with `-demo` (in-memory, nothing saved).

Icon: edit the SVGs in `Icon/`, render PNGs into `Sources/Assets.xcassets/AppIcon.appiconset`. The renderer was a throwaway tool at `/tmp/iconwork/render in.svg out.png px` (may be gone; any SVG-to-PNG tool works).

## Gotchas learned the hard way

- **Signing**: needs `DEVELOPMENT_TEAM: 7FMH4D5K3D` in `project.yml` and `-allowProvisioningUpdates`. `com.personal.habits` was unavailable, so the id is `com.dushyant.habits`.
- **Untrusted developer** on the phone: Settings → General → VPN & Device Management → trust the developer.
- **Free account** supports app groups (verified). Max 7 days per install.
- **Mac sandbox** needs `ENABLE_USER_SELECTED_FILES: readwrite` or file pickers and exporters fail silently. Check with `codesign -d --entitlements - /Applications/Habits.app`.
- **`fileExporter`**: only one per view works. Settings uses a single exporter with `ExportDocument`. The folder picker and the restore importer are attached to different buttons on purpose.
- **Shell edits**: `sd` with `$1` in a `&&` chain failed silently once. Verify edits, or use the Edit tool.
- **Widget not in gallery**: the extension was verified running. Fix was refresh / restart the phone.
- **Widget data** comes from `TodaySummary.swift` (open habits first). Widgets reload through `WidgetCenter.shared.reloadAllTimelines()` after saves and when the app goes to the background.
- After soft delete, tests must check `liveCheckIns` / `liveExceptions`, not the raw arrays.

## Status and next steps

Working and shipped to both devices: everything above, version 1.3.

Not verified by hand: every new screen on a real phone, the sound on device, backup after its fix, long-run sync with conflicting edits.

Ideas the user has not asked for yet: merge unit test, sync on every change (not only on open/leave), update `plan.html`, a reminder when the 7-day install is about to expire (around 7 Dec 2026 for the current install).
