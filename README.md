# Snowfall (macOS & Windows)

A native, interactive desktop snowfall & snowman overlay for **macOS** (Swift + Metal) and **Windows** (Rust + Win32 Layered Overlay).

## One-Command Setup

### macOS (Terminal)
Downloads the latest prebuilt app (or builds locally if cloned) into `/Applications/Snowfall.app` and launches it automatically:
```bash
curl -fsSLO https://raw.githubusercontent.com/buildmyceo/snowfall/main/install.sh && chmod +x install.sh && ./install.sh
```
Or inside a cloned folder:
```bash
./install.sh
```

### Windows 10 / 11 (PowerShell)
Downloads the latest `Snowfall.exe` release (or installs Rust & builds from source automatically), installs to `%LOCALAPPDATA%\Snowfall`, creates Start Menu & Desktop shortcuts, and launches it:
```powershell
iwr -UseBasicParsing https://raw.githubusercontent.com/buildmyceo/snowfall/main/install.ps1 -OutFile install.ps1; powershell -ExecutionPolicy Bypass -File .\install.ps1
```
Or inside a cloned folder:
```powershell
.\install.ps1
```

> If you push to a custom repo slug `<owner>/<repo>`, pass `SNOWFALL_REPO=<owner>/<repo>` before running the command.

---

## Features

- **Whole-Screen Snowfall**: Smooth desktop snowfall over all open windows or behind windows on your desktop.
- **Direct Snow Picking & Snowman Building**: No toolbars or mode switching — grab snow directly from the bottom snowbank or window tops, roll growing snowballs, and stack 3 snowballs to create an animated Snowman!
- **Fall-Impact Breaking & Right-Click Customization**: Drop snowballs or snowmen from height to shatter and mix into the snowbank; right-click any Snowman to change Hats (Top Hat, Santa Hat, Beanie, Royal Crown, Headphones), Scarves, or Accessories (Sunglasses, Pipe, Candy Cane, Bowtie).
- **Red Snowplow Truck**: Auto-triggers once accumulated bottom snow crosses your configured height limit (preserving your snowmen!).
- **Red / Yellow Rope Mini-Truck**: Lowers from the top of the screen on a braided rope, collects window-top snow in its blade mound, and spills/dumps it down onto the bottom snowbank.
- **Window-Top Snow & Shake-to-Spread**: Snow accumulates along visible open window tops and icicles; moving or shaking a window smoothly sheds and fans snow down onto the snowbank below.
- **Snow in Full Screen Toggle**: By default, true full-screen apps keep only bottom snow & snowmen — turn **Snow in Full Screen** ON in the menu bar / tray anytime so snow falls even in full screen! Snow always continues falling normally across zoomed/maximized windows.

---

## Manual Build from Source

- **macOS (macOS 13+):**
  ```bash
  ./scripts/build_app.sh
  ```
- **Windows (Windows 10/11 + Rust):**
  ```powershell
  .\windows\build_windows.ps1
  ```

## Shortcuts

- **macOS:** `⌥⌘S` (Drop Snowman) • `⌥⌘P` (Send Plows) • `⌥⌘F` (Pause/Resume) • `⌥⌘G` (Wind Gust) • `⌥` + Drag (Slingshot / Brush)
- **Windows:** `Ctrl+Alt+S` (Drop Snowman) • `Ctrl+Alt+P` (Send Plows) • `Ctrl+Alt+F` (Pause/Resume) • `Ctrl+Alt+G` (Wind Gust) • `Alt` + Drag on snowball (Slingshot throw)
