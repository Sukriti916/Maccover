# CozyDesktop

CozyDesktop is a native macOS 13+ menu-bar app for weather, desktop snow, and a handful of cozy toys. It is a single universal binary with no third-party dependencies: AppKit, SwiftUI, Combine, CoreGraphics, QuartzCore, AVFoundation, and Foundation only.

The menu-bar icon opens a control center. A transparent overlay covers each display, ignores the mouse, and floats above normal windows without joining the window cycle. Clicks and typing keep going to whatever is underneath.

## Features

- Master switch, Battery Saver (15 fps), auto-pause while a fullscreen app is frontmost, and sound
- Five presets: Cozy Night, Snow Day, Quiet Rain, Spring Petals, Clear
- Ten scenes: Snow, Rain with window splashes, Storm, Autumn Leaves, Cherry Petals, Fireflies, Meteors, Mist, Clouds, Clear
- Intensity and wind
- Layered snow sprites, sculpted drifts, and a miniature winter street with walkers
- Time of day (Auto, Morning, Day, Evening, Night) that retints the snow, lights the streetlamps, and can restyle a bundled wallpaper
- City search and live forecast from the Open-Meteo geocoding and forecast APIs (no API key). WMO weather codes map onto scenes
- Six bundled winter wallpapers, plus one-click restore of the desktop image that was set before the first change
- Snow that settles on window tops and along the Dock, rides with a slow drag, and breaks loose when a window is shaken
- A quick pointer shake swirls the desktop like a snow globe
- Option-drag to roll a snowball. Stack three to build a snowman (hat, scarf, carrot, chime)
- Bury Desktop, Send Snowplough, Freeze Screen (scrape with the pointer, double-click to thaw), Light Fireplace, and Fairy Lights (Warm White, Festive, Twinkle)
- Clear Snowmen and Reset Snow
- Lemon Squeezy license activation. Local builds stay unlocked while `testingUnlocked` is `true`

Low Power Mode uses the same 15 fps cadence as Battery Saver.

## Requirements

- macOS 13 Ventura or later
- Apple silicon or Intel
- Xcode 16 command-line tools (`xcrun`, `swiftc`, `sips`, `iconutil`, `codesign`, `hdiutil`) to build

The overlay does not install an event tap and does not request Accessibility or Screen Recording permission. Window-edge snow uses whatever on-screen window frames the system already returns to this process. Forecasts are requested only after you search for a city. License checks run only when you activate a key (or, in a paid build, when a stored key is validated).

## Project layout

```
Sources/CozyDesktop/     Swift sources
Resources/Wallpapers/    Six 2560×1440 winter photographs
Resources/appicon-source.jpg
Info.plist               Bundle id app.cozydesktop.CozyDesktop, LSUIElement, macOS 13
scripts/build-app.sh     Icon, universal swiftc build, ad-hoc or Developer ID sign
scripts/package-dmg.sh   Drag-to-Applications disk image
scripts/entitlements.plist
.github/workflows/build-macos.yml
```

## Local build

```bash
bash scripts/build-app.sh
open build/CozyDesktop.app
```

The script compiles twice with `xcrun swiftc -O -wmo -swift-version 5`, once for `arm64-apple-macos13.0` and once for `x86_64-apple-macos13.0`, then `lipo`s a universal Mach-O. It builds `AppIcon.icns` from `Resources/appicon-source.jpg`, copies the wallpapers into the bundle, and checks the signature with `codesign --verify --deep --strict`.

```bash
bash scripts/package-dmg.sh
open build/CozyDesktop.dmg
```

The disk image is named CozyDesktop and contains the app plus an Applications shortcut.

## Continuous integration

`.github/workflows/build-macos.yml` runs on every push, pull request, and manual dispatch, on `macos-15`. It builds the app, packages the DMG, zips the bundle, and uploads two artifacts:

- `CozyDesktop-dmg`
- `CozyDesktop-app-zip`

CI ad-hoc signs unless `SIGN_IDENTITY` is present in the environment.

## Apple Developer ID, hardened runtime, notarization

1. Enroll in the Apple Developer Program and create a **Developer ID Application** certificate in Keychain.
2. Build and sign with hardened runtime:

```bash
export SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
bash scripts/build-app.sh
bash scripts/package-dmg.sh
```

`scripts/entitlements.plist` is an empty entitlement set. CozyDesktop is not sandboxed: it sets the desktop wallpaper and reads on-screen window frames. Hardened runtime still allows outgoing HTTPS.

3. Store a notarytool profile once:

```bash
xcrun notarytool store-credentials "cozydesktop-notary" \
  --apple-id "you@example.com" \
  --team-id "TEAMID" \
  --password "app-specific-password"
```

4. Submit and staple:

```bash
xcrun notarytool submit build/CozyDesktop.dmg \
  --keychain-profile "cozydesktop-notary" \
  --wait
xcrun stapler staple build/CozyDesktop.dmg
spctl --assess --type open --verbose build/CozyDesktop.dmg
```

`ITSAppUsesNonExemptEncryption` is `false` because the app only uses the system HTTPS stack.

## Lemon Squeezy licensing

`LicenseManager.testingUnlocked` in `Sources/CozyDesktop/LicenseManager.swift` is `true`, so every feature works without a purchase during development and in CI.

Before a paid release:

1. Create a Lemon Squeezy product that issues license keys.
2. Set `testingUnlocked` to `false` and ship that build.
3. Customers paste a key into the License section. CozyDesktop `POST`s it to `https://api.lemonsqueezy.com/v1/licenses/activate` with JSON `{"license_key","instance_name"}`. A stored key is validated with `POST /v1/licenses/validate`.
4. The key and instance id are kept in the user's `UserDefaults`. The server remains the source of truth.

While the flag is `true`, a successful activation is still reported, and the overlay does not lock.

## Branding

| | |
| --- | --- |
| Product | CozyDesktop |
| Bundle id | `app.cozydesktop.CozyDesktop` |
| Category | Weather |
| Minimum system | macOS 13.0 |
| Icon | `Resources/appicon-source.jpg` (1024×1024), rendered to `AppIcon.icns` at build time |

Wallpapers in `Resources/Wallpapers/`:

- Aurora Lake — `aurora-lake.jpg`
- By the Fire — `by-the-fire.jpg`
- Cabin Light — `cabin-light.jpg`
- Lantern Path — `lantern-path.jpg`
- Rain Glasshouse — `rain-glasshouse.jpg`
- Snowbound Bookshop — `snowbound-bookshop.jpg`

The first time a wallpaper is applied, CozyDesktop stores each display's current desktop URL and can put it back with **Restore Original Wallpaper**. Dynamic Time Wallpaper, on by default, writes a graded Morning, Day, Evening, or Night JPEG into Application Support and points the desktop at that file. Restore turns dynamic mode off so the saved original stays put.

## Behavior notes

- Default cadence is 30 fps. Battery Saver and Low Power Mode use 15 fps and a smaller particle budget. The timer drops to 2 fps while the overlay is off or paused.
- Fullscreen detection looks for a frontmost-app window that covers a display. The overlay hides until that app leaves fullscreen.
- Option-drag snowballs, frost scraping, thaw double-clicks, and the snow-globe shake are global gestures. They are ignored while the pointer is over the menu-bar icon or the control center.
- Fireplace audio is a looping synthesized crackle on `AVAudioEngine`. The snowman chime is four short tones. Both stay silent when Sound is off, and the engine stops when nothing is playing.
