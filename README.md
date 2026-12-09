<div align="center">

<img src="docs/media/icon.png" alt="Splits icon: a white monitor outline with one vertical divider on a black rounded square" width="112" height="112" />

# Splits

**One monitor, several screens. No new hardware.**

A macOS menu bar app that splits an external monitor into 2 to 4 independent screens. Each one gets its own menu bar, its own full-screen space and its own Mission Control, and your windows stay where you left them when you split or join.

**[Website](https://ybz-splits.vercel.app)**

<p>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-111111?style=flat-square" />
  <img alt="SwiftUI and AppKit" src="https://img.shields.io/badge/SwiftUI_·_AppKit-111111?style=flat-square" />
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square" />
  <img alt="Tested on Apple Silicon" src="https://img.shields.io/badge/tested-Apple_Silicon-111111?style=flat-square" />
  <img alt="Dark and light" src="https://img.shields.io/badge/dark_%26_light-themes-111111?style=flat-square" />
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-1d1d1f?style=flat-square" />
</p>

<p>
  <a href="#highlights">Highlights</a> ·
  <a href="#features">Features</a> ·
  <a href="#see-it-in-action">See it in action</a> ·
  <a href="#compatibility">Compatibility</a> ·
  <a href="#install">Install</a> ·
  <a href="#usage">Usage</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#privacy-and-the-recording-indicator">Privacy</a> ·
  <a href="#architecture">Architecture</a>
</p>

<br />

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/hero-dark.png" />
  <source media="(prefers-color-scheme: light)" srcset="docs/media/hero-light.png" />
  <img src="docs/media/hero-dark.png" alt="The Splits settings window on the Monitors pane: a portrait PA278CV split into two stacked screens at 50% each, with layout, quality and Join screens controls" width="70%" />
</picture>

</div>

<br />

Splits lives in the menu bar. Tell it which monitors to split and how, and it does the rest: it splits them when they're plugged in, keeps each window in the part it was in, and puts everything back when you join. The settings window is black, white and grey, follows the YBZ Design System, and comes in a dark and a light theme that follow your Mac.

<br />

## Highlights

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Real screens, not zones</h3>
      Each part is a display macOS knows about: its own menu bar, its own full-screen space, its own Mission Control. Apps maximise into a part, not across the monitor.
    </td>
    <td width="50%" valign="top">
      <h3>Draw the lines</h3>
      Two to four parts, side by side or stacked. Drag a divider on a to-scale preview of your monitor and it snaps to halves, thirds and quarters.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>Your layout survives</h3>
      Split and join work like drawing or erasing a line. A window keeps its place and size, a window that filled its part fills the same area afterwards, and full-screen apps go back to full screen.
    </td>
    <td width="50%" valign="top">
      <h3>Plug in and forget</h3>
      Splits remembers each monitor and splits it the moment it's connected, at login, or when the Mac wakes. Join by hand and it stays joined until the next plug-in.
    </td>
  </tr>
  <tr>
    <td colspan="2" valign="top">
      <h3>A way out, always</h3>
      <b>⌃⌥⌘J</b> joins everything at once, even if the pointer wanders off. If Splits ever quits while split, it puts your windows back the next time it opens.
    </td>
  </tr>
</table>

<br />

## Features

### Splitting
- **2 to 4 parts per monitor**, side by side or stacked. Auto picks side by side for landscape monitors and stacked for portrait ones.
- **Custom sizes** by dragging dividers. Each part stays at least 15% of the monitor and at least 480 points wide (or tall), so apps still fit.
- **Sharp text**: render a part at 2x for crisper text in the same space, at the cost of some GPU.
- **Refresh rate** per monitor: match the monitor, 60 Hz or 30 Hz.
- **Identify screens** shows a big number on each part for three seconds.

### Windows
- **Layout-preserving split and join.** Each window goes to the part holding most of it, at the same place and size. A window that's too big is shrunk to fit and gets its size back when you join.
- **Filled windows stay filled.** A window that covers its part fills its new area exactly.
- **Full screen comes back.** Full-screen apps leave full screen to be moved, then go back to full screen on their part, or on the whole monitor after a join.
- **Nothing gets lost behind the parts.** While split, any window that lands on the covered monitor (a new window, one restored from the Dock) is moved into its part within a second.

### Automatic
- **Split on connect.** Tick a monitor once and it's split whenever it's plugged in, when Splits opens, and after the Mac wakes.
- **Remembers each monitor** by vendor, model and serial number, so the choice survives replugging and restarts. Identical monitors with placeholder serials are told apart by port.
- **Open at login** so Splits is in the menu bar before you need it.
- **Crash recovery.** If Splits quits unexpectedly while split, it puts the windows back on the next launch before splitting again.

### When something goes wrong
- **A detailed log** of every split, join, display change, capture and window move, with timings, in *Settings → Log*. Errors are marked in red.
- **One click to copy it.** *Copy log* puts the whole log on the clipboard, *Copy problems* only the warnings and errors, each with a header describing your Mac, displays and layouts. If something fails, the menu offers *Something went wrong — Copy log*.

### Personality
- **A living menu bar icon.** It shows how the monitor is split, and a divider draws itself in while Splits works. It stays still when Reduce Motion is on.
- **A short, dry voice** in the menu, onboarding and settings, in English and Portuguese.

<br />

## See it in action

<img src="docs/media/demo.gif" alt="A to-scale preview of an ultrawide monitor: the divider between two parts slides left and right, then the monitor is split into three parts and resized to 25%, 50% and 25%" width="100%" />

<sub>Dragging dividers on an ultrawide, then splitting it into three. Also available as <a href="docs/media/demo.mp4">MP4</a>.</sub>

<br /><br />

<table>
  <tr>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/media/monitors-dark.png" />
        <source media="(prefers-color-scheme: light)" srcset="docs/media/monitors-light.png" />
        <img src="docs/media/monitors-dark.png" alt="The Monitors pane with a portrait monitor split into three stacked parts at 40%, 35% and 25%, sharp text on and the refresh rate matching the monitor" width="100%" />
      </picture>
      <br /><b>Monitors.</b> Layout, sizes and quality for each monitor.
    </td>
    <td width="50%" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/media/behaviour-dark.png" />
        <source media="(prefers-color-scheme: light)" srcset="docs/media/behaviour-light.png" />
        <img src="docs/media/behaviour-dark.png" alt="The Behaviour pane with Split on connect and Open at login switched on, the emergency join shortcut, and a note on Display Settings" width="100%" />
      </picture>
      <br /><b>Behaviour.</b> What Splits does when you're not looking.
      <br /><br />
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/media/about-dark.png" />
        <source media="(prefers-color-scheme: light)" srcset="docs/media/about-light.png" />
        <img src="docs/media/about-dark.png" alt="The About pane showing the version and a link to ybz.vercel.app" width="100%" />
      </picture>
      <br /><b>About.</b> Version and author.
    </td>
  </tr>
  <tr>
    <td colspan="2" valign="top">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/media/menubar-dark.png" />
        <source media="(prefers-color-scheme: light)" srcset="docs/media/menubar-light.png" />
        <img src="docs/media/menubar-dark.png" alt="Six menu bar icon states: joined, drawing the line, split in two, split in three, side by side, and four across" width="100%" />
      </picture>
      <br /><b>Menu bar icon.</b> Joined, busy, and the shape of the current split.
    </td>
  </tr>
</table>

<sub>Screenshots are rendered with sample data: a portrait PA278CV and an LG ultrawide.</sub>

<br />

## Compatibility

**Works on macOS 27.2.1** on Apple Silicon, tested with an ASUS PA278CV in portrait. Splits needs **macOS 14 Sonoma or later**.

Splits relies on a private macOS API (`CGVirtualDisplay`) that Apple doesn't document. It may behave differently on other macOS versions, other Macs or other monitors, and an update can break it without warning.

**Tried it? Tell us.** Whether it worked or not, [open a compatibility report](https://github.com/YassineBenZriouil/Splits/issues/new?template=compatibility.md) with your macOS version, chip and monitor. Every report helps the next person know what to expect.

<br />

## Install

There's no signed or notarised release. You build Splits on your own Mac, which takes about a minute.

### Prerequisites

- macOS 14 or later
- Xcode Command Line Tools: `xcode-select --install`

### Build and install

```sh
git clone https://github.com/YassineBenZriouil/Splits.git
cd Splits
./build.sh --install
```

`--install` copies `Splits.app` to `/Applications` and opens it. Splits has no Dock icon: look for the monitor icon in the menu bar. `./build.sh` on its own builds `build/Splits.app` without installing.

### If macOS blocks it

Splits isn't notarised by Apple. If macOS refuses to open it, go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the Splits message. You can also right-click `Splits.app` in Applications and choose **Open**. You only need to do this once.

### Permissions

On first launch, a window asks for two permissions:

1. **Accessibility** moves windows into the parts and routes the pointer. Click **Allow**, then switch **Splits** on in the list.
2. **Screen Recording** shows each part on the monitor. Click **Allow**, then switch **Splits** on in the **top** list, *Screen & System Audio Recording*. The *System Audio Recording Only* list below it is the wrong one. Splits records only its own virtual screens, to show them on your monitor. No picture is saved or sent (see [Privacy](#privacy-and-the-recording-indicator)).
3. If Splits isn't in a list, click **+**, choose **Splits** in Applications and switch it on.
4. Click **Reopen Splits**. macOS only confirms the permissions after a restart.

Nothing leaves your Mac. Splits only records its own virtual screens, to show them on your monitor.

### Keep permissions across rebuilds (optional)

By default `build.sh` signs Splits ad hoc, so every rebuild counts as a new app and macOS asks for both permissions again. If a code-signing identity called **Splits Local Signing** is in your login keychain, `build.sh` signs with it instead and the permissions survive rebuilds. To create one (it stays on your Mac):

```sh
cat > splits-sign.cnf <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Splits Local Signing
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config splits-sign.cnf -keyout splits.key -out splits.crt
/usr/bin/openssl pkcs12 -export -inkey splits.key -in splits.crt -out splits.p12 -passout pass:splits
security import splits.p12 -k ~/Library/Keychains/login.keychain-db -P splits -T /usr/bin/codesign
rm splits-sign.cnf splits.key splits.crt splits.p12
```

Then rebuild with `./build.sh --install` and grant the permissions one last time. `codesign -dr - /Applications/Splits.app` should show `certificate leaf` instead of `cdhash`.

<br />

The **[website](https://ybz-splits.vercel.app)** has the steps too.

## Usage

Everything is in the menu bar icon.

| To | Do |
|---|---|
| Split or join | *Split screens* / *Join screens* |
| Choose which monitors split | Tick them under *Screens to split*. Your choice is saved |
| Split or join one monitor while split | Toggle it under *Screens to split* |
| See which part is which | *Identify screens* |
| Change layout, sizes or quality | *Settings…* (⌘,). A split monitor re-splits live |
| Split on plug-in | *Split automatically* (on by default) |
| Start with your Mac | *Open at login* |
| **Undo everything, right now** | **⌃⌥⌘J**, even if the pointer is lost |
| See what happened, copy it for a bug report | *Settings… → Log*, or *Something went wrong — Copy log* after an error |

### Automatic split

With *Split automatically* on, Splits splits every ticked monitor when Splits starts with it connected, when it's plugged in, and when the Mac wakes. Joining by hand keeps a monitor joined until it's plugged in again. Unplugging a split monitor removes its parts cleanly, and macOS moves its windows to the remaining screens.

### Quality

- **Sharp text** renders a part at 2x and scales it onto the monitor: crisper text with the same amount of space, at the cost of more GPU work and memory. If macOS refuses the 2x mode, the part falls back to its normal resolution.
- **Refresh rate** matches the monitor by default. A rate macOS refuses for a virtual display falls back to 60 Hz.

<br />

## How it works

macOS can't split a physical display, so Splits fakes it convincingly:

1. **Virtual displays.** For each part, Splits creates a virtual display of exactly that size with the private `CGVirtualDisplay` API.
2. **Live video.** ScreenCaptureKit streams each virtual display into a borderless window covering the matching part of the real monitor. Frames go straight to the screen, with no fades and no detour through the main thread.
3. **Pointer routing.** An event tap moves the pointer at native speed inside a part and teleports it only when it crosses into another part or display, so movement follows what you see. The pointer is drawn on top in real time and never reaches the covered monitor.
4. **Window moves.** Accessibility moves each window between the real monitor and the parts on split and join, keeping your layout.

### Known limitations

- **Private API.** `CGVirtualDisplay` may change or disappear in a future macOS release.
- **The real monitor stays in System Settings → Displays.** It's the screen that shows the parts, so macOS has to keep it on. Splits keeps every window and the pointer off it, so in practice you only use the parts.
- **Other Spaces are out of reach.** Only windows on the monitor's current Space can be moved. Windows on its other Spaces stay there until you switch to them; minimised windows move when you restore them.
- **The parts are video.** Expect a little latency and some GPU and battery use (more with sharp text). macOS shows its screen-recording indicator while split ([why](#privacy-and-the-recording-indicator)).
- **The built-in display is never split.**

<br />

## Privacy and the recording indicator

While a monitor is split, macOS shows its screen-recording indicator in the menu bar. That's expected, and here's why.

macOS doesn't draw virtual screens anywhere. To show Splits 1, 2 and the rest on your monitor, Splits records each virtual screen with ScreenCaptureKit and plays it back, live, in a window over the matching part of the real monitor. That recording is the only way to do it, and macOS doesn't let any app hide the indicator.

- **What's captured:** only Splits' own virtual screens. Never your other displays, never audio.
- **What isn't:** no saved images and no network. Splits has no network code at all. Each frame goes straight to your monitor and is replaced by the next one. The only things Splits saves are its settings, its [log](#troubleshooting-and-logs) (no window titles, nothing from your screens) and, while split, which windows sit on each part (app, title and position) so it can put them back after a crash. That record is cleared when you join.
- **When it shows:** only while a monitor is split. Join, or press ⌃⌥⌘J, and the indicator goes with it.
- **The occasional prompt:** now and then macOS asks whether Splits may keep recording the screen. Choose **Allow**, or the parts go dark.

The same explanation is in the app, under **Settings → Behaviour**.

<br />

## Troubleshooting and logs

Splits writes down what it does: launches and permissions, monitors appearing and disappearing, sleep, wake and lock, every split and join with its timing, each part's virtual display and capture (down to the first frame), window moves that fail, and every error. Open **Settings → Log** to read it, newest first, or switch to **Problems** to see only warnings and errors.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/log-dark.png" />
  <source media="(prefers-color-scheme: light)" srcset="docs/media/log-light.png" />
  <img src="docs/media/log-dark.png" alt="The Log pane: Copy log, Copy problems, Show in Finder and Clear buttons, an All / Problems filter, and log lines with times, levels and categories, the newest one an error marked in red" width="100%" />
</picture>

- **Copy log** copies everything; **Copy problems** copies only the warnings and errors plus the last 40 lines for context. Both start with a header: Splits and macOS versions, the Mac's chip, every display (size, pixels, refresh rate), the current split, each monitor's layout, the permissions and *Split automatically*. Paste it straight into an [compatibility report](https://github.com/YassineBenZriouil/Splits/issues/new?template=compatibility.md).
- When an error happens, the menu bar menu shows **Something went wrong — Copy log** (copies the problem report) and **Open log…** until you've looked.
- The log is also on disk at `~/Library/Logs/Splits/splits.log` (*Show in Finder*). It rolls over to `splits.1.log` at 2 MB. Splits also writes to the unified log: in Console.app, filter on the subsystem `com.ybz.splits`, or run `log stream --predicate 'subsystem == "com.ybz.splits"'`.
- **What's never in it:** window titles and anything from your screens. It holds app names, display models, sizes, IDs and timings.
- *Clear* empties the log in the app and on disk.

<br />

## Architecture

There's no Xcode project and no package manager: `build.sh` writes the `Info.plist`, compiles every file in `Sources/` with `swiftc`, and signs the app. Splits is an `LSUIElement` app, so it has no Dock icon.

### Project structure

```
Splits/
├── build.sh                  # build, sign, and (with --install) install to /Applications
├── Sources/
│   ├── Splits.swift          # app, menu, virtual displays, capture, pointer routing, window moves, permissions
│   ├── Log.swift             # SplitsLog: thread-safe activity log, file, unified log, copied reports
│   ├── LogView.swift         # the Log pane in settings
│   ├── Layout.swift          # MonitorLayout (direction, sizes, quality), persistence, ExternalDisplay
│   ├── Personality.swift     # Voice (all copy, English and Portuguese) and the living menu bar icon
│   ├── SettingsWindow.swift  # the settings window
│   ├── SettingsViews.swift   # Monitors, Behaviour and About panes, the to-scale preview with dividers
│   ├── YBZTheme.swift        # YBZ Design System tokens and controls in SwiftUI
│   └── VirtualDisplay.h      # private CoreGraphics virtual display interfaces
├── .github/ISSUE_TEMPLATE/
│   └── compatibility.md      # "works / doesn't work on my Mac" report
└── docs/media/               # README images and demo
```

### Settings

Splits keeps its settings in `UserDefaults` (domain `com.ybz.splits`): which monitors split automatically, each monitor's layout, whether automatic splitting is on, and a small crash-recovery record while split. *Open at login* uses `SMAppService`.

<br />

## Tech stack

- **Swift 6** with **SwiftUI** (menu, settings, onboarding) and **AppKit** (overlay windows)
- **ScreenCaptureKit** for the live video of each part
- **CoreGraphics** (`CGVirtualDisplay`, event taps, display configuration)
- **Accessibility API** for moving windows
- **ServiceManagement** for *Open at login*
- **YBZ Design System** for the interface

<br />

## License

[MIT](LICENSE).

<br />

## Author

Made by **Yassine Ben Zriouil**: [ybz.vercel.app](https://ybz.vercel.app) · [GitHub @YassineBenZriouil](https://github.com/YassineBenZriouil)

---

<div align="center"><sub>Made with care by <a href="https://ybz.vercel.app">YBZ</a>.</sub></div>
