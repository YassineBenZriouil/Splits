# CLAUDE.md

Guidance for Claude Code when working in this repository.

## What it is

Splits is a macOS menu bar app that splits an external monitor into 2 to 4 independent screens. Each part has its own menu bar, its own full-screen Space and its own Mission Control. It's written in Swift 6 with SwiftUI (menu, settings, onboarding) and AppKit (overlay windows, `NSApp`). It's an `LSUIElement` app, so there's no Dock icon. It needs macOS 14 or later and is tested on macOS 27.2.1 on Apple Silicon.

macOS can't split a physical display, so Splits fakes it:

1. Each part is a **virtual display** created with the private `CGVirtualDisplay` API, declared in `Sources/VirtualDisplay.h` and imported as an Objective-C bridging header. Its vendor ID is `0xEEEE`, which is how Splits tells its own displays apart.
2. **ScreenCaptureKit** streams each virtual display into a borderless overlay window covering the matching region of the physical monitor.
3. A **CGEvent tap** routes the cursor so movement follows what you see. The cursor is drawn on top in real time.
4. **Accessibility** moves app windows between the physical monitor and its parts on split and join.

It needs two permissions: Screen Recording and Accessibility.

## Commands

There is no Xcode project and no package manager.

- `./build.sh` builds `build/Splits.app`: it writes the Info.plist, compiles with `swiftc` and signs.
- `./build.sh --install` does the same, then kills the running copy (`pkill -f Splits.app/Contents/MacOS`), replaces `~/Documents/App/Splits.app` (where the user keeps every app they run; `/Applications` on machines without that folder) and opens it. **This restarts the user's live app.** If it is split, the windows on its parts get moved by macOS. Ask before installing when the user is working.
- To compile-check without touching `build/`:
  `swiftc -O -parse-as-library -import-objc-header Sources/VirtualDisplay.h Sources/*.swift -o <scratch>/splits-check`
- The build compiles `Sources/*.swift`, so **source files must stay flat in `Sources/`**. Subfolders are not compiled.
- There are no tests or lint. The gate is a build with 0 errors and 0 warnings. SourceKit in the editor reports false "cannot find X in scope" errors across files and for the bridging header; trust `swiftc`.

## Signing and permissions

- macOS ties the Screen Recording and Accessibility permissions to the app's designated requirement. `build.sh` signs with a local self-signed identity, **"Splits Local Signing"**, from the login keychain when it's there. The requirement is then `identifier "com.ybz.splits" and certificate leaf = H"…"`, which stays the same across rebuilds, so the permissions survive.
- Without that identity it falls back to ad-hoc signing (`codesign -s -`). Every rebuild is then a new app to macOS and both permissions must be granted again.
- Check the signature with `codesign -dr - ~/Documents/App/Splits.app`.
- To reset permissions while debugging, run `tccutil reset ScreenCapture com.ybz.splits` and `tccutil reset Accessibility com.ybz.splits`. Screen Recording has to be enabled in the **top** list of "Screen & System Audio Recording", not "System Audio Recording Only".
- The bundle ID is `com.ybz.splits` and the version is `0.1.0`. Both are set in `build.sh`.

## Files

- **`Sources/Splits.swift`**: the engine.
  - **`SplitsApp`**: the `@main` app. It shows a `MenuBarExtra` whose label is `MenuBarIcon`. The menu has status, error, *Something went wrong — Copy log* and *Open log…* (only while `LogStore.unseenErrors > 0`), *Screens to split* toggles, Split/Join, Identify, *Split automatically*, *Open at login*, *Settings…* (⌘,), *Permissions…* and Quit.
  - **`Half`**: one part. It owns a `CGVirtualDisplay` and its modes (refresh rate, and HiDPI at 2x pixels), an overlay `NSWindow` at main-menu level + 1 that ignores the mouse, an `SCStream`, a video layer and a cursor layer.
  - **`Splitter`** (`@MainActor`, `ObservableObject`): state and every split, join and auto-split decision.
    - Main functions: `start`, `add`, `remove`, `replace`, `join`, `stop`, `quit`, `checkDisplays`, `dropDisconnected`, `restoreArrangement`, `identify`, `setLayout`, `setSelected`.
    - It conforms to `SplitsBackend` for the settings window (see `SettingsWindow.swift`).
  - **`MouseRouter`**: the event tap. It maps a logical cursor in physical space to the matching virtual display, and catches the emergency ⌃⌥⌘J shortcut (key code 38).
  - **`WindowGeometry`**: pure geometry: region choice by area, fit, fill and grow.
  - **`SplitSession`**: crash-recovery state saved in UserDefaults.
  - **`WindowMover`**: Accessibility window moves: `moveAsync`, `sweep`, full-screen exit and restore, `recover`.
  - **`Permissions`**: Accessibility and Screen Recording checks and requests.
  - **`Onboarding`**: the permissions window.
- **`Sources/Log.swift`**: `SplitsLog`, the activity log.
  - Call `SplitsLog.debug/info/warning/error(category, message, details)` from any thread. Levels: `LogLevel`; categories: `LogCategory` (`app`, `permissions`, `display`, `split`, `join`, `layout`, `capture`, `window`, `mouse`, `session`, `settings`).
  - `LogCore` (private, `NSLock`) keeps a ring buffer of the last 3000 `LogEntry`s, appends each line to `~/Library/Logs/Splits/splits.log` on a utility queue (rotated to `splits.1.log` at 2 MB) and mirrors it to `os.Logger` (subsystem `com.ybz.splits`, one category per `LogCategory`).
  - `LogStore` (`@MainActor`, `ObservableObject`) is what SwiftUI watches: `entries` (published at most every 0.2 s) and `unseenErrors` (errors since `SplitsLog.markSeen()`).
  - `SplitsLog.report(problemsOnly:)` builds the copied text: a header (versions, macOS, chip, every display, then `Splitter.diagnostics()` through `SplitsLog.context`: permissions, auto-split, state, chosen monitors, layouts, parts) and the entries.
  - `MonitorLayout.logSummary` describes a layout in one line.
- **`Sources/LogView.swift`**: `LogPane` (Settings → Log): *Copy log*, *Copy problems*, *Show in Finder*, *Clear*, an All / Problems filter, newest entry first. Level tags: errors in `#ff3b30`, warnings in bold grey. Opening the pane or copying marks errors as seen.
- **`Sources/Layout.swift`**:
  - `MonitorLayout` (Codable): `direction` (`auto`, `sideBySide` or `stacked`), `sizes` (fractions), `hiDPI`, `refreshRate` (`nil` means match the monitor).
  - Helpers: `normalized()`, `normalized(on:)`, `partRects(on:)`, `minFraction(for:sideBySide:parts:)`.
  - `LayoutStore` (persistence) and `ExternalDisplay` (what the UI lists).
- **`Sources/Personality.swift`**:
  - `Voice` holds **all user-facing copy**: short, dry, friendly, in English and Portuguese.
  - `MenuBarIconState` and `MenuBarIcon` draw a monochrome template monitor glyph with dividers. While busy, a divider draws itself in. `IconTicker` drives that animation and it's static under Reduce Motion.
- **`Sources/SettingsWindow.swift`**: one settings `NSWindow` (820×600, transparent title bar, frame autosaved as `SplitsSettings`). It also holds `extension Splitter: SplitsBackend`.
- **`Sources/SettingsViews.swift`**:
  - `SplitsBackend` protocol and `SettingsRoot`, with a 200pt sidebar for Monitors, Behaviour, About and Log. `SettingsWindow.show(splitter:pane:)` opens it on a pane (the `.splitsShowSettingsPane` notification switches an open window). The Log pane scrolls its own list; the others scroll as a whole.
  - `MonitorPreview` draws a scale preview with draggable dividers. They snap to ½, ⅓ and ¼, and the layout is saved only when the drag ends because saving re-splits live.
- **`Sources/YBZTheme.swift`**: YBZ Design System tokens turned into SwiftUI.
  - `YBZPalette` light and dark, plus the `ybz` environment value.
  - Type, radius and spacing: `YBZType`, `YBZRadius`, `YBZSpace`.
  - Controls: `YBZCard`, `SettingsRow`, `YBZSegmented`, `YBZOnOff`, `YBZPrimaryStyle`, `YBZGhostStyle`, `YBZBadge`, `YBZErrorNote`, `MicroLabel`.
- **`Sources/VirtualDisplay.h`**: private CoreGraphics interfaces (`CGVirtualDisplay`, `CGVirtualDisplayDescriptor`, `CGVirtualDisplayMode`, `CGVirtualDisplaySettings`).
- **`.github/ISSUE_TEMPLATE/compatibility.md`**: a "works or doesn't work on my Mac" report asking for macOS, chip, monitor, layout, what happened, and the copied log (in a collapsed "Paste the copied log here" block).

## Behaviour and invariants

### Display keys
A monitor is identified by `vendor-model-serial`. When the serial is a placeholder (`0`, `0x01010101` or `0xFFFFFFFF`), `-u<CGDisplayUnitNumber>` is appended so identical monitors stay apart. `migrateLegacyKeys()` moves settings from an old key to the new form when exactly one connected display and one saved key match. Never key anything by `CGDirectDisplayID`, because IDs change on replug.

### Auto-split
- Only keys that *newly appear* trigger it. `lastSeen` is empty at launch, so selected monitors split about 2 s after start.
- The reconfiguration caused by a manual join or ⌃⌥⌘J must never re-split. Virtual displays are excluded because of their `0xEEEE` vendor ID.
- If the permissions read as missing, the check retries every 3 s without consuming `lastSeen`.
- Display changes are debounced by 1.5 s and re-checked on wake.

### Unplug
A split monitor that goes **offline** (`CGGetOnlineDisplayList`) has its parts torn down without moving windows, because the physical target is gone (`stop(moveWindows: false)`). A sleeping monitor counts as online.

### Join order
`join()` stops the sweeper first, otherwise it would move windows straight back. Then it moves every window from the parts to the matching physical region, then removes the parts, then restores full screen after 1.5 s. Quit joins first, then terminates.

### Emergency
The ⌃⌥⌘J shortcut, run errors, SIGTERM/SIGINT/SIGHUP and `willTerminate` all call `stop()` directly: immediate and best effort, with no waiting for full-screen animations and no full-screen restore.

### Window moves
- A window goes to the region holding most of its area. It's ignored if less than 25% of it is on the regions, or if another display holds more.
- It keeps its place relative to the region. A window covering 95% or more of its region's visible area fills the target's visible area.
- Splits records frames *before* creating the virtual displays, because macOS shuffles windows when displays appear.
- Move order is size first when shrinking, then position, size, position. The result is verified; after repeated failures the window shrinks to 80%.
- Shrunk windows get their original size back on join.
- Only windows on the current Space are reachable through Accessibility.

### Full screen
Full-screen windows leave full screen (`AXFullScreen = false`) before a move, and the move waits up to about 2.5 s for them to settle. After a split they're put back into full screen on their part (after 0.8 s), and after a join on the physical monitor (after 1.5 s). The emergency paths and the sweeper don't restore full screen.

### Sweeper
Every 1 s while split, it first filters with `CGWindowListCopyWindowInfo`: layer-0 windows with at least 25% of their area on the covered regions. Only those apps are asked through Accessibility. Every 5 s it saves the crash-recovery session, and only when that window set has changed.

### Crash recovery
`SplitSession` is marked active while split and cleared on a clean join. At launch, if it's still marked and Accessibility is granted, `WindowMover.recover` puts the saved windows back before any auto-split. It matches by app and title, or by app alone when that app has a single window.

### Frame path
Frames are shown straight from each part's capture queue (`.userInteractive`) inside a `CATransaction` with actions disabled. The video, cursor and root layers have `contents`, `bounds`, `position` and similar actions set to `NSNull`. `currentFrame` keeps the IOSurface's pixel buffer alive while it's on screen. Never hop frames to the main thread and never re-enable implicit animations, because that caused visible stutter. Capture settings: BGRA, `queueDepth` 6, no audio, no scaling, capture size equal to the part in physical pixels, `minimumFrameInterval` of 1/refresh. The refresh rate follows the monitor, with 60 Hz as the fallback.

### Layout limits
- 2 to 4 parts.
- Each part is at least `max(0.15, 480 pt / monitor length along the split)`, but never more than an equal share.
- Portrait monitors default to stacked parts and landscape monitors to side by side.
- `setLayout` on a split monitor re-splits it live through `replace`.

### Arrangement
`restoreArrangement` puts the physical displays back where they were and parks the virtual displays to the right, as a translated copy of the physical layout. The real monitor always stays listed in Display Settings: it's the screen that shows the parts.

## Logging

- Log every decision and failure the user might ask about: what happened, on which display or part, and timings in ms (`SplitsLog.ms(since:)`). Errors that reach the user (`Splitter.error`, `run` failures) are logged at `.error` with domain and code.
- **Privacy: never log window titles, window contents, or anything captured from a screen.** App names (`WindowMover.appName`), display models and keys, sizes, IDs and timings only. The log is pasted into public issues.
- No logging per frame or per mouse event. The capture path logs only the first frame of each part (time to first frame) and a frame count on teardown. Repeating failures are throttled (window move failures log on try 1 and every 10th).
- `Half` is the stream's `SCStreamDelegate`: `didStopWithError` is logged as an error and surfaced in `Splitter.error` via `onStreamError`.
- Behaviour must not change because of logging: log around the existing calls, never instead of them.
- Copy for the Log pane and menu items lives in `Voice`.

## Persistence (UserDefaults, domain `com.ybz.splits`)

| Key | Contents |
|---|---|
| `selectedDisplays` | `[String]`: display keys that split automatically. If nothing is saved, landscape externals are selected. |
| `autoSplit` | `Bool`, default `true`. |
| `layouts` | `[displayKey: Data]`: JSON-encoded `MonitorLayout`. |
| `splitSession.active` | `Bool`: whether the last run was split. |
| `splitSession.windows` | `Data`: JSON `[SplitSession.Entry]`. |
| `NSWindow Frame SplitsSettings` | Settings window frame (AppKit). |

*Open at login* uses `SMAppService.mainApp` and isn't stored in UserDefaults. The log lives outside UserDefaults, in `~/Library/Logs/Splits/` (`splits.log`, `splits.1.log`).

## UI rules

- **YBZ Design System** (`~/Documents/Pro/YBZ-Design-System`): black, white and greys only. `#ff3b30` is only for errors. No accent colours, gradients, shadows or emoji. Use SF Pro (the system font), uppercase micro-labels with +0.12em tracking, cards with radius 16, and a 200pt sidebar. Use custom YBZ controls, not stock blue macOS controls.
- Follow the system theme: colours come from the SwiftUI colour scheme (`YBZPalette`), in both light and dark.
- **All copy goes through `Voice`**, with English and Portuguese via `L(en, pt)`, which picks Portuguese when the Mac's first preferred language is Portuguese. Keep the voice short and dry, with clarity first.
- Motion stays small: the menu bar icon only animates while busy and is static under Reduce Motion.
- The About pane credits **Yassine Ben Zriouil** with a link to `https://ybz.vercel.app` only. **Never put a GitHub or repo link in the app UI.**

## Testing

- **Never split, join or re-split the user's monitors without their explicit OK.** It moves their real windows, and `./build.sh --install` restarts their running app. Compile-check instead.
- Geometry can be unit-tested off-app: `WindowGeometry` and `MonitorLayout` are pure.
- To screenshot the UI, render the SwiftUI views off-screen with `ImageRenderer` and mock `SplitsBackend` data. Never show a window, steal focus or capture the real desktop.

## Rules

- Work directly on `main`. No branches and no worktrees.
- Commit messages never mention Claude or AI, and never include a `Co-Authored-By` trailer.
- Never put an email address anywhere: code, docs, commits or `build.sh`. The author is Yassine Ben Zriouil.
- `LICENSE` is MIT and **must keep the original copyright line** next to Yassine's. The license requires it. There are no other credits to the original project in the repo or the UI.
- Markdown filenames are uppercase (`README.md`, `CLAUDE.md`).
- Signing material (keys, `.p12`) never goes in the repo. The identity lives only in the login keychain.
