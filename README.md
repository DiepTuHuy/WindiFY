<p align="center">
  <img src="docs/images/Logo.png" alt="Windify logo" width="120">
</p>

<h1 align="center">Windify</h1>

<p align="center">
  A Dynamic Island for the MacBook notch.<br>
  It hides inside the notch and expands on hover into the tools you reach for all day.
</p>

<p align="center">
  <img src="docs/images/hero.gif" alt="Windify expanding from the notch and switching between pages" width="720">
</p>

<p align="center">
  <a href="https://github.com/DiepTuHuy/WindiFY/releases/latest"><b>Download</b></a> ·
  <a href="#features">Features</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="LICENSE">License</a>
</p>

---

## Download

1. Open the [**Releases**](https://github.com/DiepTuHuy/WindiFY/releases/latest) page and download `Windify.zip`.
2. Unzip it and drag **Windify.app** into your `Applications` folder.
3. Open it. Because the app is not notarized by Apple, macOS will block the first launch:
   go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
   Or run this once in Terminal: `xattr -dr com.apple.quarantine /Applications/Windify.app`
4. Grant the permissions it asks for (see [Permissions](#permissions)).

**Requirements:** a MacBook with a notch (Apple Silicon) running macOS 26 or later. Windify only attaches to the built-in display.

## Features

Hover the notch to expand it. Swipe left and right, or use the tabs, to switch pages.

<table>
  <tr>
    <td width="50%"><img src="docs/images/music.png" alt="Music page"><br><b>Music</b><br>Now Playing from any app, with artwork, controls and synced lyrics.</td>
    <td width="50%"><img src="docs/images/clipboard.png" alt="Clipboard page"><br><b>Clipboard</b><br>History that recognizes links, colors, emails and one-time codes.</td>
  </tr>
  <tr>
    <td><img src="docs/images/shelf.png" alt="File shelf page"><br><b>File shelf</b><br>Drop files on the notch to park them, drag them back out anywhere.</td>
    <td><img src="docs/images/timer.png" alt="Timer page"><br><b>Timer</b><br>Countdown and Pomodoro, with a live indicator beside the notch.</td>
  </tr>
  <tr>
    <td><img src="docs/images/calendar.png" alt="Calendar page"><br><b>Calendar</b><br>Month view and your upcoming events.</td>
    <td><img src="docs/images/clock.png" alt="Clock page"><br><b>Clock</b><br>Local time plus a world clock.</td>
  </tr>
  <tr>
    <td><img src="docs/images/stat.png" alt="Stats page"><br><b>Stats</b><br>Memory usage and battery / charger status at a glance.</td>
    <td><img src="docs/images/controls.png" alt="Controls page"><br><b>Controls</b><br>Volume and brightness (with an on-notch HUD) and quick modes like Focus and keep-awake.</td>
  </tr>
  <tr>
    <td><img src="docs/images/notif.png" alt="Notifications in the notch"><br><b>Notifications</b><br>System notifications appear in the notch instead of the corner banner.</td>
    <td><br><b>Lock screen</b> <i>(experimental)</i><br>A music card with a full-screen artwork and lyrics mode.</td>
  </tr>
</table>

The island is solid black by default. Settings has two optional looks: a glass gradient, and a lens glass that bends whatever is behind the island.

## Permissions

| Permission | Why |
|---|---|
| Accessibility | Read notification text so it can be shown in the notch. |
| Screen Recording | Only for the optional lens glass effect. |
| Calendars | Show upcoming events (asked when you open the Calendar page). |

## Build from source

You need Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and CMake: `brew install xcodegen cmake`.

```bash
git clone --recursive https://github.com/DiepTuHuy/WindiFY.git
cd WindiFY

# Now Playing helper
cd ThirdParty/mediaremote-adapter
mkdir -p build && cd build && cmake .. && cmake --build . && cd ../../..

# Generate the project and build a ready-to-run app in dist/
ADHOC=1 scripts/package.sh
open dist/Windify.app
```

To work on the code, run `xcodegen generate` in the repo root and open `Windify.xcodeproj`. Set `DEVELOPMENT_TEAM` in `project.yml` to your own Apple team first. Run the tests with `xcodebuild test -project Windify.xcodeproj -scheme Windify -destination 'platform=macOS'`.

## Project structure

```
src/          Swift source of the app (App, IslandKit, Activities, Notifications, ...)
tests/        Unit tests (WindifyTests target)
docs/         README images (images/), early experiments (spikes/)
scripts/      package.sh (Release build into dist/), run-release.sh
ThirdParty/   mediaremote-adapter (git submodule)
project.yml   XcodeGen spec; Windify.xcodeproj is generated from it
dist/         Packaged app and zip (git-ignored, created by scripts/package.sh)
```

## Good to know

Windify is a personal project that relies on undocumented macOS behavior in a few places (notification capture, the lock screen overlay, Now Playing access), so a macOS update can break individual features. The lock screen card has not been verified on a real locked screen yet. The interface text is currently partly Vietnamese.

## Credits

- [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause) for Now Playing access.
- [LRCLIB](https://lrclib.net) for synced lyrics. Only the track title, artist, album and duration are sent.
- Inspired by Alcove and Canopy. Not affiliated with either.

## License

Windify is released under the [PolyForm Noncommercial License 1.0.0](LICENSE) © 2026 Huy Diep.

- **Free for personal and other non-commercial use:** use it, study it, change it and share it, as long as you keep the license and the copyright notice.
- **Commercial use needs permission:** selling the app or a modified version, bundling it in a paid product, or using it for a business requires a separate license from the author. Open an issue or contact the author via GitHub to ask.

This is a source-available license, not an OSI-approved open source license.

The `ThirdParty/mediaremote-adapter` submodule is a separate project by ungive and stays under its own license (BSD 3-Clause).
