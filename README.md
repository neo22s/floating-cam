<p align="center">
  <img src="assets/icon.png" width="96" alt="Floating Camera icon">
</p>

<h1 align="center">Floating Camera</h1>

<p align="center">A small, native macOS menu bar app that keeps your camera floating above everything else.</p>

<p align="center">macOS 14+ · Swift + AppKit · No dependencies · MIT</p>

<p align="center"><code>brew install --cask neo22s/floating-cam/floating-camera</code></p>

![Floating Camera floating over a desktop](assets/hero.png)

## Features

- **11 shapes**: Rectangle, Vertical Rectangle, Rounded Square, Square, Circle, Heart, Star, Hexagon, Pentagon, Diamond, Capsule.
- **Size slider** from 160 to 800 pt, keeping the selected shape's aspect ratio.
- **Resize directly on the overlay**: drag along the selected shape's perimeter, keeping its aspect ratio and saving the new size.
- **Zoom** the image inside the shape from 100% to 300%.
- **English or Spanish UI**, following macOS by default.
- **Border** width/color, **opacity**, and **rounding** (Rectangle, Vertical Rectangle, Rounded Square and Square).
- **Camera** selection, **480p / 720p / 1080p / 4K** capture (720p by default), and **15/24/30/60 fps** (30 fps by default). 4K is offered only when the active camera supports it.
- **Android as a webcam** over USB: the phone's cameras in the overlay, up to 4K, with no app installed on the phone. Needs `adb` and Android 12+.
- **Full Screen** with `⌃⌥F`; press `Esc` to go back to the floating window.
- **Portrait or landscape**, following the phone's rotation.
- **Mirror**, **Always on Top**, all Spaces, and full-screen support.
- **Cursor highlight**: a click-through ring that follows the pointer across all screens, shrinks briefly on click, with its own **Cursor** menu for size, color (same palette as Border), opacity and **Hide when Idle**. It also appears in screen recordings.
- **Keys overlay**: shows the last 1–20 keys you type (10 by default) inside one rounded box, with no gaps between letters, wrapping lines when needed. Its **Keys** menu has size, history, color and screen position (6 corners/centers). Needs Accessibility permission.
- **About** window with version, license, repository URL and author.
- Drag to move; **Reset Position** centers the overlay on the current screen.
- **Hide/Show** with `⌃⌥H`. The menu bar icon changes, the camera indicator turns off, and CPU drops to zero.
- **Auto-update** from GitHub Releases. The app checks once every 30 days on launch and also has a manual **Check for Updates…** menu item.
- Menu bar only: no Dock icon, no windows in the app switcher.

## Requirements

- macOS 14.0 or later.
- A camera (built-in, external, Continuity Camera, or Desk View), or an Android phone on a USB cable.
- To build: Xcode Command Line Tools (`xcode-select --install`). Xcode is not required.
- For the Android webcam: `adb` (`brew install --cask android-platform-tools`) and Android 12 or newer with USB debugging enabled.

## Install

### Homebrew (recommended)

```bash
brew install --cask neo22s/floating-cam/floating-camera
```

That pulls the cask from the [homebrew-floating-cam](https://github.com/neo22s/homebrew-floating-cam) tap, which mirrors `Casks/floating-camera.rb` from this repository. Every release bumps it, so there is nothing to maintain by hand.

```bash
brew upgrade --cask --greedy floating-camera   # update
brew uninstall --cask floating-camera          # remove
brew uninstall --cask --zap floating-camera    # remove, including preferences
```

The app also updates itself from GitHub Releases, so with Homebrew you can simply leave it alone.

### From source

```bash
git clone https://github.com/neo22s/floating-cam.git
cd floating-cam
chmod +x build.sh
./build.sh
open build/FloatingCamera.app
```

Install to `/Applications` and launch:

```bash
./build.sh --install
```

Build a universal binary:

```bash
./build.sh --universal
```

The local build is ad-hoc signed. macOS may show a Gatekeeper warning on another Mac. Right-click the app and choose **Open**, or remove the quarantine attribute:

```bash
xattr -dr com.apple.quarantine /Applications/FloatingCamera.app
```

## Usage

Allow camera access on first launch. Click the aperture icon in the menu bar.

| Menu | Action |
| --- | --- |
| Camera ▸ | Choose the active camera. |
| Android Webcam ▸ | Phone over USB: device, camera, quality and frame rate, or back to the Mac camera. |
| Shape ▸ | Choose one of eleven shapes. |
| Border ▸ | Width and color. |
| Size | Resize the overlay from 160 to 800 pt. |
| Opacity | Overlay opacity, 10–100%. |
| Rounding | Rounds Rectangle, Vertical Rectangle, Rounded Square and Square. Shown only for those shapes. |
| Zoom | Digital crop of the camera image, 100–300%. |
| Cursor ▸ | Show Cursor Highlight, Hide when Idle, Size (20–160 pt), Opacity (10–100%) and Color. |
| Keys ▸ | Show Keys, Size (12–48 pt), History (1–20), Color and Position (top/bottom left, center or right). |
| Advanced ▸ | Resolution, Frame Rate, Mirror, Always on Top, Reset Position, Check for Updates and Language. |
| About Floating Camera… | Opens a small window with version, license, repository and author. |
| Hide / Show Camera | Toggles the overlay and stops/restarts the camera session. |
| Quit | Quit the app. |

Resolution and Frame Rate fall back to the closest preset supported by the camera. Resolutions the active camera cannot deliver are greyed out (for example, **4K** on a built-in FaceTime camera). **Language** can be System (default), English or Español; System follows the macOS language.

Drag inside the overlay to move it. Drag the invisible 20 pt band centered on the shape's perimeter or use the **Size** slider to resize from 160 to 800 pt; the overlay scales proportionally around its center and remembers its size. The pointer changes to a directional resize cursor over the band, including for Circle, Heart and Star. Right-click the overlay for **Hide Camera**, **Reset Position** and **Quit**. The app does not steal focus until you click the overlay.

### Resolution and performance

Resolution and frame rate change the camera capture settings. They mainly affect camera bandwidth, GPU/memory use, heat, and image quality; CPU can look similar because the preview is hardware-accelerated. In a sample run on a MacBook Air, CPU stayed around 5–9% at 480p, 720p, and 1080p, and at both 15 and 30 fps, with roughly 145 MB of memory. The big saving is **hiding** the camera: the capture session stops completely and CPU drops to 0%.

- **480p**: lowest camera load.
- **720p**: recommended balance (default).
- **1080p**: best quality on most cameras, highest camera/GPU load.
- **4K**: only available on cameras that support it (e.g. Continuity Camera or a 4K USB camera). Highest bandwidth and heat.

## Updates and releases

The app checks `https://api.github.com/repos/<owner>/<repo>/releases/latest` once every 30 days on launch. If a newer version exists, it offers to download and install it, then relaunches. The updater verifies the bundle identifier and version, installs over the current app, removes the download quarantine attribute, and relaunches. If the app folder is not writable, it opens the release page instead.

GitHub Actions builds the app on every push/PR and creates a release when a `v*` tag is pushed. The build injects the repository metadata into `Info.plist`, so CI-built apps update from their own release feed. The same workflow updates `Casks/floating-camera.rb` with the new version and SHA256, and the [tap](https://github.com/neo22s/homebrew-floating-cam) mirrors that file within six hours, so `brew` picks the release up without any manual step.

To publish a release:

1. Bump `CFBundleShortVersionString` in `Info.plist`.
2. Commit, then push a matching tag:

```bash
git tag v1.1.1
git push origin v1.1.1
```

The workflow verifies that the tag and `Info.plist` version match, builds a universal app, packages `FloatingCamera.zip`, creates the GitHub Release using `RELEASE_NOTES.md`, and commits the matching Homebrew cask update.

For a local build with updates enabled:

```bash
GITHUB_REPOSITORY=owner/floating-cam ./build.sh --universal
```

Without repository metadata, auto-update is disabled. The manual check will explain this. The build script reads the GitHub `origin` remote automatically when present; CI injects the repository. Because the app is ad-hoc signed, a rebuilt/updated app may ask for camera permission again.

## Troubleshooting

- **Camera does not start**: System Settings → Privacy & Security → Camera, enable Floating Camera, then reopen the app.
- **No cameras found**: Check that the camera is connected and not in use by another app. Continuity Camera can take a moment to appear.
- **Overlay behind a window**: Turn on **Always on Top**.
- **Hotkey does nothing**: Another app may own `⌃⌥H`; use the menu.
- **Keys do not appear**: Allow Floating Camera in System Settings → Privacy & Security → Accessibility (the *Keys* menu shows **Allow Accessibility…** while the permission is missing). Local builds are ad-hoc signed, so each rebuild changes the signature and macOS stops matching the old permission: run `tccutil reset Accessibility com.floatingcamera.app`, reopen the app and grant it again. The Cursor highlight does not need any permission.
- **Gatekeeper blocks the app**: The build is ad-hoc signed. Right-click → Open, or use the quarantine command above.
- **Reset settings**: `defaults delete com.floatingcamera.app`

## Testing

```bash
./test.sh
```

The tests cover settings and migration, shape paths, aspect/size and screen geometry, localization, FPS/resolution mapping, version comparison, GitHub release parsing, cursor/keys overlay settings and layout, keycap formatting and About metadata. They run in CI on every push and pull request. UI, camera, and update-install behaviour still need a manual smoke test.

## Contributing

Keep it KISS and DRY: native Swift/AppKit, no third-party dependencies, camera work off the main thread, UI on the main thread. Run `./test.sh` and test shapes, size, camera switching, hide/show, multi-monitor, and Always on Top before submitting.

## License

MIT. See [LICENSE](LICENSE). Based on the original Floating Camera by Tomás Menezes (@tomasmenezes), also MIT. The app icon is from that project.

The Android webcam feature ships `scrcpy-server` from [scrcpy](https://github.com/Genymobile/scrcpy), Apache-2.0, and talks to it over its documented protocol. It is executed on the phone through `adb` and removed when the stream stops.
