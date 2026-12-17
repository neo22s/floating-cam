# Floating Camera 1.5.0

A lightweight, native macOS menu bar app that keeps your camera floating above everything else. No Dock icon, no Electron, no account, no analytics.

## What's new in 1.5.0

- **Cursor highlight**: a click-through ring that follows the pointer across all screens and is captured in screen recordings. On click it shrinks to 42% and bounces back so clicks are easy to spot. Its own **Cursor** menu has **Show Cursor Highlight**, **Hide when Idle** (disappears after 1.2 s without movement and returns as soon as you move or click), **Size** (20–160 pt), **Opacity** (10–100%) and **Color** (same palette as Border). It is event-driven, so it uses no CPU while idle.
- **Keys overlay**: shows the last keys you type inside one rounded box, with no gaps between letters, wrapping lines when needed. Its **Keys** menu has **Show Keys**, **Size** (12–48 pt), **History** (1–20 keys, 10 by default), **Color** (same palette as Border) and **Position** (top/bottom × left/center/right). Modifier combinations appear as `⌘C`, special keys use symbols (`↩ ⌫ ⎯ ␣` for space) and the box adapts contrast for the chosen color. Needs Accessibility permission; the menu shows **Allow Accessibility…** while it is missing and picks the permission up without reopening the app.
- **About window**: **About Floating Camera…** opens a small window with the app icon, version, MIT license, clickable repository URL, author (Chema, @neo22s) and credit to the original author.
- Everything from 1.4.0 remains: 11 shapes, resize from the perimeter, zoom, border/opacity/rounding, 480p/720p/1080p/4K capture, 15/24/30/60 fps, Android phone as a USB webcam over `adb`, full screen with `⌃⌥F`, automatic portrait/landscape, mirror, always on top and all Spaces.

![Floating Camera shapes](https://raw.githubusercontent.com/neo22s/floating-cam/master/assets/shapes.png)

## Download and install

1. Download **FloatingCamera.zip** from the Assets section below.
2. Unzip it and drag **FloatingCamera.app** to `/Applications`.
3. Open the app and allow camera access when macOS asks.

Requires **macOS 14 or later** and a camera (built-in, external, Continuity Camera, or Desk View). For the Android webcam: `adb` and USB debugging on the phone.

This build is **ad-hoc signed**, so Gatekeeper may warn on first launch. Right-click the app and choose **Open**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/FloatingCamera.app
```

## How to use it

The aperture icon appears in the menu bar. Click it to open the menu.

- **Camera** — the Mac's cameras, and the connected Android phone with its own cameras underneath.
- **Shape** — Circle, Rounded Square, Rectangle, Vertical Rectangle, Square, Heart, Star, Hexagon, Pentagon, Diamond or Capsule.
- **Border** — width and color.
- **Size** — resize from 160 to 800 pt with the slider or by dragging the shape's perimeter. The shape keeps its aspect ratio.
- **Opacity** — 10–100%.
- **Rounding** — rounds Rectangle, Vertical Rectangle, Rounded Square and Square. It only appears for those shapes.
- **Zoom** — crop the image inside the shape from 100% to 300%.
- **Cursor** — toggle the cursor highlight, hide it when idle, adjust size, opacity and color.
- **Keys** — toggle the keystroke box, adjust size, history length, color and screen position.
- **Advanced** — resolution (480p/720p/1080p/4K), frame rate (15/24/30/60 fps), orientation, mirror, always on top, reset position, check for updates and language. Resolution and frame rate adapt to the active source.
- **Full Screen** — `⌃⌥F`; `Esc` returns to the floating window.
- **Hide Camera** — hides the overlay and stops the capture session. Use `⌃⌥H` from anywhere.
- **About Floating Camera…** — version, license, repository and author.
- **Quit** — quits the app.

Drag anywhere inside the overlay to move it, or drag its perimeter to resize it. **Reset Position** centers it on the current screen. Right-click the overlay (or use a two-finger tap) for **Hide Camera**, **Reset Position** and **Quit Floating Camera**.

### Keys and Accessibility

The Keys overlay needs Accessibility access in **System Settings → Privacy & Security → Accessibility**. Open **Keys → Allow Accessibility…** to grant it. Because releases are ad-hoc signed, macOS may ask for the permission again after updating the app; if it does not appear in the list, reset and reopen the app:

```bash
tccutil reset Accessibility com.floatingcamera.app
```

The Cursor highlight does not need any permission.

### Android phone as a camera

1. Enable **Developer options → USB debugging** on the phone.
2. Plug it in, choose **File transfers**, and accept the “Allow USB debugging?” prompt.
3. Open **Camera** and pick the phone, then one of its cameras.

Pick 1080p unless you need the extra detail for the zoom: 4K runs at 30 fps with about 2% CPU, but it heats the phone more.

## License

MIT. See [LICENSE](LICENSE). Based on the original Floating Camera by Tomás Menezes (@tomasmenezes), also MIT. The app icon is from that project.

The Android webcam feature ships `scrcpy-server` from [scrcpy](https://github.com/Genymobile/scrcpy), Apache-2.0, and talks to it over its documented protocol. It is executed on the phone through `adb` and removed when the stream stops.
