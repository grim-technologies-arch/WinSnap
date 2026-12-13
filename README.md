# WinSnap

A lightweight, native Swift/SwiftUI macOS menu-bar utility that brings **Windows 10/11 window management and desktop conveniences** to macOS — and cleanly restores stock macOS behavior whenever you toggle it off or quit.

## Install

Run this in Terminal (requires macOS 14+ and Xcode Command Line Tools):

```bash
curl -fsSL https://raw.githubusercontent.com/grim-technologies-arch/WinSnap/main/scripts/install.sh | bash
```

This builds `WinSnap.app` from source, signs it with a persistent local certificate (so macOS remembers your Accessibility permissions across updates), installs it to `/Applications/WinSnap.app`, and launches it.

### Build From Source Manually

```bash
git clone https://github.com/grim-technologies-arch/WinSnap.git
cd WinSnap
./scripts/build-app.sh
open build/WinSnap.app
```

---

## Features

- **Windows 10/11 Aero Snap** — Drag windows to the top edge to maximize, left/right edges for 50/50 split, or corners for 25% quarters with a translucent Windows 11 Acrylic preview overlay. Dragging a snapped window away restores its original size under your cursor.
- **Windows 11 Snap Layouts** — Hover over any window's green zoom button (or press `⌃⌥Z`) to pick from 6 split/grid layouts (`50/50`, `67/33`, `3 Columns`, `Half + Quarters`, `2×2 Grid`, `25/50/25`).
- **True Maximize** — Clicking a window's green button maximizes it within the desktop instead of launching a separate macOS Full Screen Space (`⌥ + Click` still triggers native macOS behavior).
- **Per-Window `Alt+Tab` (`⌘ Tab` / `⌥ Tab`)** — Replaces macOS's app-only `⌘Tab` with a Windows 11-style grid showing **live window previews** (including minimized windows), with `W` to close and `Esc` to cancel.
- **Keyboard Window Snapping** — `Win+Arrow` style shortcuts using `⌃⌥ + Arrows` (plus quarters and multi-monitor movement).
- **Built-in Clipboard History (`⌘⇧V`)** — Floating searchable clipboard history with pinning and instant paste, inspired by Windows 11 `Win+V` (customizable to `⌥V`, `⌥⇧V`, or `⌃⇧V`).
- **Finder Cut & Paste (`⌘X` → `⌘V`)** — Move files in Finder using Cut & Paste like Windows Explorer without affecting normal text editing.
- **Independent External Mouse Scroll** — Optional toggle to reverse scroll direction *only* for external mouse wheels while keeping MacBook trackpad Natural Scrolling untouched.
- **Zero Lock-In** — Automatically suspends macOS's built-in drag-to-edge tiling while active and restores your exact original macOS settings whenever WinSnap is disabled or quit.

---

## Keyboard Shortcuts

| Action | Shortcut |
|---|---|
| Snap Left / Right Half | `⌃ ⌥ ←` / `⌃ ⌥ →` |
| Maximize / Top Quarter | `⌃ ⌥ ↑` |
| Restore / Bottom Quarter / Minimize | `⌃ ⌥ ↓` |
| Quarters (TL / TR / BL / BR) | `⌃ ⌥ U` / `I` / `J` / `K` |
| Move to Previous / Next Monitor | `⌃ ⌥ ⌘ ←` / `→` |
| Open Snap Layouts Picker | `⌃ ⌥ Z` |
| Per-Window Switcher (Alt+Tab) | `⌘ Tab` or `⌥ Tab` |
| Clipboard History (Win+V) | `⌘ ⇧ V` *(configurable)* |
| Finder Move File (Cut & Paste) | `⌘ X` → `⌘ V` |

---

## Permissions

1. **Accessibility** *(required)* — Needed for window snapping, global shortcuts, Finder Cut & Paste, and mouse scroll flipping. Click the WinSnap menu bar icon → **Grant Access...**
2. **Screen Recording** *(optional)* — Needed only for live window thumbnail previews in the `⌘Tab` / `⌥Tab` switcher.

## License

MIT — see [LICENSE](LICENSE).
