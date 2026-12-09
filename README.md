# Splits

**Split an ultrawide or portrait monitor into two to four independent screens on macOS.**

Each part behaves like a real display: its own menu bar, its own full-screen space, its own Mission Control.
By default landscape monitors are split left/right and portrait monitors top/bottom, in two equal parts;
each monitor can have its own layout (direction, 2–4 parts, custom sizes, quality).

> ⚠️ **Experimental.** Splits relies on a private macOS API (`CGVirtualDisplay`). Apple may change or
> remove it in any macOS update.

## How it works

macOS cannot split a physical display, so Splits fakes it:

1. For each part, it creates a **virtual display** of exactly that size (same refresh rate as the monitor unless you pick one, 60 Hz fallback).
2. It streams each virtual display with **ScreenCaptureKit** into a borderless window that covers the matching part of the physical monitor.
3. It **routes the mouse**: the cursor moves at native speed inside a part and is teleported only when it crosses into another part or display, so movement follows what you see. The cursor never reaches the covered monitor itself. It is drawn on top in real time, not taken from the video.
4. Split and join work like drawing or erasing a line: each window keeps its place and size within the part it is in (a window across the line goes to the part holding most of it, shrunk to fit), maximised windows fill their new part, and full-screen windows leave full screen and fill it. While split, Splits also moves any window that lands on the covered monitor (new windows, windows restored from the Dock, windows that refused the first move) into its part every second.

**The real monitor stays listed in System Settings → Displays.** It is what shows the video of the parts,
so macOS has to keep it on; there is no way to hide a connected display. Splits keeps everything off it
instead, so in practice you only use the parts.

## Requirements

- macOS 14 Sonoma or later (Apple Silicon recommended)
- Xcode Command Line Tools (`xcode-select --install`)
- Permissions: **Screen Recording** (to show the parts) and **Accessibility** (to route the mouse and move windows)

## Install

There is no signed release; build it from source:

```sh
git clone https://github.com/YassineBenZriouil/Splits.git && cd Splits && ./build.sh --install
```

`--install` copies the app to `/Applications` and opens it. It lives in the menu bar (▭▭ icon).
On first launch a window walks you through the two permissions: click **Allow** on each one, enable
Splits in System Settings (if it is not listed, use **+** and pick Splits in Applications), then click
**Reopen Splits** (macOS only confirms the permissions after a restart).

> Rebuilding produces a new ad-hoc signature, so macOS asks for the permissions again after each build.
> You can reopen the permissions window any time from the menu → *Permissions…*.

## Usage

| Action | How |
|---|---|
| Choose which monitors to split | Menu → *Screens to split* (landscape monitors are selected until you pick; your choice is saved) |
| Split / join | Menu → *Split screens* / *Join screens* |
| Split or join one monitor while active | Toggle it in *Screens to split* |
| See which part is which | Menu → *Identify screens* |
| Layout per monitor (direction, 2–4 parts, sizes, HiDPI, refresh rate) | Menu → *Settings…* (⌘,). Changes apply live to a split monitor |
| Split on plug-in | Menu → *Split automatically* (on by default) |
| Start with your Mac | Menu → *Open at login* |
| **Emergency: undo everything** | **⌃⌥⌘J** (works even if the mouse gets lost) |

## Automatic split

With *Split automatically* on, Splits splits every monitor ticked in *Screens to split*:

- when Splits starts (for example at login) and the monitor is already connected;
- whenever the monitor is plugged in (also after waking the Mac).

Monitors are remembered by vendor, model and serial number, so the choice survives replugging and
restarts. Joining by hand (menu or **⌃⌥⌘J**) keeps the monitor joined until it is plugged in again.
Unplugging a split monitor removes its parts cleanly; macOS moves its windows to the remaining screens.

## Quality

- **HiDPI** renders a part at 2x and scales it onto the monitor: sharper text with the same amount of
  space, at the cost of more GPU work and memory. If macOS refuses the 2x mode, the part falls back to
  its normal resolution at the same size.
- **Refresh rate** defaults to the monitor's. A rate macOS refuses for a virtual display falls back to 60 Hz.

## Known limitations

- Uses the private `CGVirtualDisplay` API, which may break in future macOS releases.
- When a display appears or disappears, macOS rearranges windows on **all** screens. That happens on split and join and cannot be prevented from the outside.
- The real monitor stays in System Settings → Displays (see *How it works*).
- Full-screen windows on the monitor are taken out of full screen and then moved into a part.
- Only windows on the monitor's current Space can be reached. Windows on its other Spaces stay there
  until you join; minimised windows are moved when you restore them.
- Windows larger than a part are shrunk to fit and stay smaller after joining.
- The parts are a video of the virtual display: expect a small amount of latency and GPU use (more with HiDPI).
- The built-in display is never split.

## License

[MIT](LICENSE)
