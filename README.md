# Snowfall (macOS & Windows)

A native, interactive desktop snowfall & snowman overlay for **macOS** (Swift + Metal) and **Windows** (Rust + Win32 Layered Overlay).

## Features

- **Whole-Screen Snowfall**: Smooth desktop snowfall over all open windows or behind windows on your desktop.
- **Direct Snow Picking & Snowman Building**: No toolbars or mode switching — grab snow directly from the bottom snowbank or window tops, roll growing snowballs, and stack 3 snowballs to create an animated Snowman!
- **Fall-Impact Breaking & Right-Click Customization**: Drop snowballs or snowmen from height to shatter and mix into the snowbank; right-click any Snowman to change Hats (Top Hat, Santa Hat, Beanie, Royal Crown, Headphones), Scarves, or Accessories (Sunglasses, Pipe, Candy Cane, Bowtie).
- **Red Snowplow Truck**: Auto-triggers once accumulated bottom snow crosses your configured height limit (preserving your snowmen!).
- **Red / Yellow Rope Mini-Truck**: Lowers from the top of the screen on a braided rope, collects window-top snow in its blade mound, and spills/dumps it down onto the bottom snowbank.
- **Window-Top Snow & Shake-to-Spread**: Snow accumulates along visible open window tops and icicles; moving or shaking a window smoothly sheds and fans snow down onto the snowbank below.
- **Bottom-Only Full-Screen Mode**: Pauses falling snow automatically when an app is full screen while keeping your bottom snowbank and snowmen alive.

---

## macOS Install & Build

### Run Prebuilt App
- Open `dist/Snowfall.dmg` and drag **Snowfall.app** into **Applications**, or run:
  ```bash
  open dist/Snowfall.app
  ```

### Build from Source (macOS 13+)
```bash
chmod +x scripts/build_app.sh scripts/generate_icon.swift
./scripts/build_app.sh
```

**macOS Shortcuts:** `⌥⌘S` (Drop Snowman) • `⌥⌘P` (Send Plows) • `⌥⌘F` (Pause/Resume) • `⌥⌘G` (Wind Gust)

---

## Windows Install & Build (Windows 10 / 11)

The Windows version lives in [`windows/`](windows) with **zero external crate dependencies** and includes a native click-through transparent desktop overlay, System Tray menu, global hotkeys, and startup toggle (`HKCU\...\Run`).

### Prebuilt Binary
Download `Snowfall-Windows-x64.zip` from **GitHub Releases** (or CI Artifacts), extract it, and run `Snowfall.exe`. Right-click the snowflake icon in the Windows System Tray for settings.

### Build from Source (Windows)
Requires [Rust](https://rustup.rs/) (`stable`):
```powershell
.\windows\build_windows.ps1
```
Output executable: `dist\Snowfall-Windows-x64.exe`

**Windows Shortcuts:** `Ctrl+Alt+S` (Drop Snowman) • `Ctrl+Alt+P` (Send Plows) • `Ctrl+Alt+F` (Pause/Resume) • `Ctrl+Alt+G` (Wind Gust) • `Alt` + Drag on snowball (Slingshot throw)
