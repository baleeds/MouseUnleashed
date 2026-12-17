# Mouse Unleashed

A menu bar app that gives the Magic Mouse trackpad-style gestures:

| Gesture on the mouse | Does | Same as on a trackpad |
|---|---|---|
| One finger | Scroll (macOS default) | Two-finger scroll |
| Two fingers up | Mission Control (all open windows) | Three fingers up |
| Two fingers down | App Exposé (this app's windows) | Three fingers down |
| Two fingers left / right | Switch spaces / full-screen apps | Three fingers left / right |

## Build and install

    ./build.sh install     # builds, copies to /Applications, and starts it
    ./build.sh             # builds build/Mouse Unleashed.app only

Then turn on **Open at Login** from the menu bar icon. `scripts/make-icon.sh` regenerates the icon.

## Disk image

    python3 -m venv .venv && .venv/bin/pip install dmgbuild   # once
    scripts/make-dmg.sh

Builds `build/Mouse-Unleashed-<version>.dmg`, which opens to the app, an arrow and an Applications
shortcut. [dmgbuild](https://github.com/dmgbuild/dmgbuild) writes the window layout directly, so
Finder automation isn't needed.

## Releasing

The app can't go on the Mac App Store: App Store apps must be sandboxed, and the sandbox forbids
reading the mouse's touch surface and posting events to the Dock. It's distributed as a notarized
disk image from GitHub Releases instead.

1. One-time: copy `signing.example.sh` to `signing.local.sh` (ignored by git) and set your `TEAM_ID`,
   install that team's **Developer ID Application** certificate, and save notarization credentials
   (see the top of `scripts/release.sh`). `build.sh` also signs with that certificate when present.
2. Bump `CFBundleShortVersionString` in `Resources/Info.plist`.
3. Run `scripts/release.sh`. It builds, signs with Developer ID, notarizes and staples
   `build/Mouse-Unleashed.dmg`.
4. Create a GitHub release tagged `v<version>` and attach the DMG, named exactly `Mouse-Unleashed.dmg`.

Don't publish builds signed with the Apple Development certificate: its name contains the Apple ID
email address, which anyone can read from the signature.

## Website

`site/` is a static page published to GitHub Pages by `.github/workflows/pages.yml` on every push to
`main` that changes it (one-time: Settings › Pages › Source: GitHub Actions). Its download button
links to `releases/latest/download/Mouse-Unleashed.dmg` in the same repository.

## Setup

1. **Accessibility**: allow Mouse Unleashed when asked (System Settings › Privacy & Security › Accessibility).
   It needs this to switch spaces and to stop the page scrolling under a two-finger swipe.
   `build.sh` signs with your Apple Development certificate if you have one, so access survives
   rebuilds. Without one it signs ad-hoc, and you must remove and re-add the app after each rebuild.
2. **System Settings › Mouse › More Gestures**: turn off *Swipe between pages* and
   *Swipe between full-screen applications*, so macOS doesn't act on the same swipes.
3. **Keyboard › Keyboard Shortcuts › Mission Control**: keep *Move left a space* (⌃←) and
   *Move right a space* (⌃→) turned on.

## How it works

- Reads raw touches from the mouse with Apple's private `MultitouchSupport` framework (as MiddleClick and BetterTouchTool do).
- A gesture needs exactly two fingers moving the same way, so a finger resting beside a scrolling finger doesn't trigger anything. Each touch fires one gesture at most.
- **Follow Fingers** (on by default): the swipe tracks your fingers like a trackpad. The app sends the Dock the same "dock swipe" events a trackpad does, so spaces slide and Mission Control opens under your fingers and can be pulled back halfway. The event format (an IOHIDEvent of type DockSwipe attached to a type-30 CGEvent, flavour DockPrimary) follows Mac Mouse Fix's research and Apple's private IOHIDEventTypes.h.
- With Follow Fingers off, each swipe fires its action at once: Mission Control and App Exposé through the Dock (`CoreDockSendNotification`), and spaces through the ⌃← / ⌃→ shortcuts.
- A scroll-event tap swallows scrolling while two fingers swipe together.

The menu has settings for sensitivity and for reversing either swipe direction.

Troubleshooting: the app logs devices, finger counts and gestures to `~/Library/Logs/MouseUnleashed.log`.
