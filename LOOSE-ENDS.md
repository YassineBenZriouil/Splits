# Loose ends

Things that can still bite users of Splits, most serious first.

1. **It depends on a private macOS API.** The virtual screens use `CGVirtualDisplay`, which Apple doesn't document. Any macOS update can change or remove it, and Splits would stop working with no warning.

2. **There's no signed release.** Users have to build Splits from source. Without the local signing certificate, every rebuild counts as a new app, so macOS asks for Screen Recording and Accessibility again. Downloaded builds would also be blocked by Gatekeeper, because Splits isn't notarized.

3. **The real monitor stays in Display Settings.** It's the screen that shows the parts, so it can't be hidden. macOS also rearranges windows on every screen whenever a display appears or disappears, so splitting and joining can disturb windows on other monitors too.

4. **Windows on other Spaces are left behind.** Splits can only see the Space that is showing. Windows on another desktop of the covered monitor, including another app's full-screen Space, stay stranded behind the parts until you switch to that Space.

5. **Full screen is lost.** Full-screen apps are taken out of full screen so they can be moved. After a split or join they're normal windows that fill their area, and they don't go back to full screen.

6. **Two identical monitors can be mixed up.** A monitor is remembered by its vendor, model and serial number. Some monitors report a placeholder serial (this PA278CV reports `16843009`, which is `0x01010101`), so two of the same model could share settings and both split automatically.

7. **If Splits crashes, nothing is cleaned up.** The mouse routing and the ⌃⌥⌘J shortcut only work while Splits is running. If it crashes or hangs while split, the virtual screens vanish, macOS puts their windows wherever it likes, and the cursor can behave oddly until Splits restarts.

8. **The parts are video.** Each part is a live capture shown on the real monitor. That adds a little lag and some GPU and battery use, and macOS shows its screen-recording indicator. Newer macOS versions also ask from time to time whether Splits may keep recording the screen.

9. **Some features haven't been tried on real hardware.** Sharp text (HiDPI), 3 and 4 parts, dragging dividers while split (which re-splits the monitor live), and unplugging or sleeping while split are written to handle these cases, but haven't been tested on a real monitor.

10. **Too-big windows stay smaller.** A window larger than its part is shrunk to fit and isn't grown back after joining. Very small parts (15% is the minimum) can also be narrower than some apps' minimum width, so those windows overflow into the next part.
