# Windify

A "Dynamic Island" for the MacBook notch. Windify hides inside the built-in notch and expands on hover into a small set of everyday tools: clipboard history, a file shelf, now-playing with synced lyrics, timers, a calendar, system controls and notifications.

It is a personal project, written natively in Swift (SwiftUI + AppKit, plus a little Metal), and modeled on apps such as Alcove and Canopy.

> **Screenshots and a demo GIF are coming soon.**
>
> **Status:** work in progress. It is built for one machine (MacBook Pro, Apple Silicon, macOS 26+) and uses private macOS APIs, so it is not App Store material and is not notarized. The UI text is currently partly Vietnamese; the docs in this repo are in English except [ARCHITECTURE.md](ARCHITECTURE.md), which is a Vietnamese design log.

## Features

The island sits in the notch and grows into one of these pages. Swipe or use the tabs to switch.

| Page | What it does |
|---|---|
| **Clipboard** | History of text, links, images and files. Detects links, colors, email addresses and one-time codes (OTP). Items marked as concealed by password managers are skipped. |
| **File shelf** | Drag files onto the notch to park them. The shelf stores references (bookmarks), not copies, and you can drag files back out. |
| **Music** | Now Playing from any app (Spotify, Apple Music, browsers, ...) with artwork, controls and a progress bar. Synced lyrics come from [LRCLIB](https://lrclib.net). |
| **Timer** | Countdown, stopwatch and Pomodoro, with a live indicator next to the notch. |
| **Clock** | Local time plus a world clock. |
| **Calendar** | Month grid and upcoming events through EventKit. |
| **Controls** | Volume and brightness HUD (replacing the system one) and quick modes such as Focus and keep-awake. |
| **Notifications** | Shows system notification banners in the notch and hides the original banner. |
| **Lock screen** *(experimental)* | A music card with a full-screen artwork and lyrics mode on the lock screen. |

Appearance: the island is solid black by default. Two optional settings add a glass look: `islandGlass` (black fading into Apple glass) and `islandLens` (a custom Metal and ScreenCaptureKit lens that bends the backdrop).

## Requirements

- A MacBook with a notch (built-in display only), Apple Silicon
- macOS 26 or later
- Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and CMake (`brew install xcodegen cmake`)

## Build and run

```bash
git clone --recursive https://github.com/DiepTuHuy/WindiFY.git
cd WindiFY

# 1. Build the MediaRemote adapter (needed for Now Playing)
cd ThirdParty/mediaremote-adapter
mkdir -p build && cd build && cmake .. && cmake --build . && cd ../../..

# 2. Generate and open the Xcode project
cd Windify
xcodegen generate
open Windify.xcodeproj
```

The project is signed with the author's Apple Development team. In `Windify/project.yml`, change `DEVELOPMENT_TEAM` to your own team (or set `CODE_SIGN_IDENTITY: "-"` for ad-hoc signing) and run `xcodegen generate` again.

To build a Release `.app` and a zip into `dist/`, run `Windify/package.sh`.

Run the tests with:

```bash
xcodebuild -project Windify.xcodeproj -scheme Windify -destination 'platform=macOS' test
```

## Permissions

| Permission | Used for |
|---|---|
| Accessibility | Reading notification text so it can be shown in the notch. |
| Screen Recording | Only for the optional lens glass effect. |
| Calendars | Upcoming events. Requested when you click in the Calendar page. |

## How it works

Each feature is a self-contained module with a data service and an island page. The island shell only knows about "activities", so features can be added or removed without touching it. See [ARCHITECTURE.md](ARCHITECTURE.md) for the design, the experiments with private APIs, and lessons learned (in Vietnamese).

```
Windify/Sources
├── IslandKit/       island panel, notch shape, hover, animation, lens glass
├── Activities/      the activity protocol and queue
├── Clipboard/  Shelf/  Music/  NowPlaying/  Lyrics/
├── Timer/  Clock/  Calendar/  SystemControls/  Notifications/
└── LockScreen/      SkyLight overlay (experimental)
Spikes/              early throwaway experiments (notch, lock screen, now playing, ...)
ThirdParty/          mediaremote-adapter (git submodule)
```

## Private APIs and caveats

Windify relies on things Apple does not document, and they can break with any macOS update:

- The lock screen overlay uses the private SkyLight window server API.
- Now Playing goes through `mediaremote-adapter`, because direct MediaRemote access is blocked on recent macOS.
- Volume and brightness keys are intercepted with an event tap so the system HUD can be replaced.
- Notification banners are read through Accessibility, and the original banner is hidden by moving its window.

The lock screen feature has not yet been verified on a real locked screen.

## Credits

- [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD 3-Clause) for Now Playing access.
- [LRCLIB](https://lrclib.net) for synced lyrics. Windify sends only the track title, artist, album and duration.
- Inspired by Alcove and Canopy. Windify is not affiliated with either.

## License

[MIT](LICENSE) © 2026 Huy Diep
