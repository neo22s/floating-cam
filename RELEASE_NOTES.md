# Floating Camera 1.4.0

A lightweight, native macOS menu bar app that keeps your camera floating above everything else. No Dock icon, no Electron, no account, no analytics.

## What's new in 1.4.0

- **Use an Android phone as a camera, over USB.** The phone's cameras appear in the menu, up to 4K, with **no app installed on the phone**: the bundled scrcpy server runs over `adb` and is removed when the stream stops. Needs `adb` (`brew install --cask android-platform-tools`) and Android 12 or newer with USB debugging enabled.
- **Cameras with names you can tell apart**: `Front · 21 mm`, `Back · 23 mm`, `Back · 17 mm · ultra wide`, `Back · 75 mm · tele`. The focal length is read from the phone (and its 35 mm equivalent computed from the sensor size when the manufacturer does not expose it).
- **Orientation** (Automatic / Portrait / Landscape) in *Advanced*. Automatic follows the phone as you turn it; the phone's stream is turned here, because scrcpy always sends it landscape.
- **Full Screen** with `⌃⌥F`, and `Esc` to go back to the floating window.
- **Honest states**: *Connecting…*, *Switching camera…*, and the last frame frozen with *No connection* when the cable drops. It reconnects on its own.
- **Settings are preferences**: resolution and frame rate stay as you chose them, even when the active camera can only deliver something lower for that session.
- **Mirror is off by default** (it was on, which looked wrong with a rear camera). Still available in *Advanced*.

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
- **Advanced** — resolution (480p/720p/1080p/4K), frame rate (15/24/30/60 fps), orientation, mirror, always on top, reset position, check for updates and language. Resolution and frame rate adapt to the active source.
- **Full Screen** — `⌃⌥F`; `Esc` returns to the floating window.
- **Hide Camera** — hides the overlay and stops the capture session. Use `⌃⌥H` from anywhere.
- **Quit** — quits the app.

Drag anywhere inside the overlay to move it, or drag its perimeter to resize it. **Reset Position** centers it on the current screen. Right-click the overlay (or use a two-finger tap) for **Hide Camera**, **Reset Position** and **Quit Floating Camera**.

### Android phone as a camera

1. Enable **Developer options → USB debugging** on the phone.
2. Plug it in, choose **File transfers**, and accept the “Allow USB debugging?” prompt.
3. Open **Camera** and pick the phone, then one of its cameras.

Pick 1080p unless you need the extra detail for the zoom: 4K runs at 30 fps with about 2% CPU, but it heats the phone more.
