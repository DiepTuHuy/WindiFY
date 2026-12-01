<a id="readme-top"></a>

<!-- PROJECT SHIELDS -->
[![Release][release-shield]][release-url]
[![Stars][stars-shield]][stars-url]
[![Issues][issues-shield]][issues-url]
[![MIT License][license-shield]][license-url]

<!-- PROJECT LOGO -->
<br />
<div align="center">
  <a href="https://github.com/DiepTuHuy/WindiFY">
    <img src="docs/images/Logo.png" alt="Windify logo" width="120" height="120">
  </a>

<h3 align="center">Windify</h3>

  <p align="center">
    A Dynamic Island for the MacBook notch.
    <br />
    It hides inside the notch and expands on hover into the tools you reach for all day.
    <br />
    <br />
    <a href="https://github.com/DiepTuHuy/WindiFY/releases/latest"><strong>Download the latest release »</strong></a>
    <br />
    <br />
    <a href="https://github.com/DiepTuHuy/WindiFY/issues/new">Report a bug</a>
    &middot;
    <a href="https://github.com/DiepTuHuy/WindiFY/issues/new">Request a feature</a>
  </p>
</div>

<!-- TABLE OF CONTENTS -->
<details>
  <summary>Table of contents</summary>
  <ol>
    <li>
      <a href="#about-the-project">About the project</a>
      <ul>
        <li><a href="#built-with">Built with</a></li>
      </ul>
    </li>
    <li>
      <a href="#getting-started">Getting started</a>
      <ul>
        <li><a href="#prerequisites">Prerequisites</a></li>
        <li><a href="#installation">Installation</a></li>
        <li><a href="#build-from-source">Build from source</a></li>
      </ul>
    </li>
    <li><a href="#usage">Usage</a></li>
    <li><a href="#permissions">Permissions</a></li>
    <li><a href="#roadmap">Roadmap</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
    <li><a href="#contact">Contact</a></li>
    <li><a href="#acknowledgments">Acknowledgments</a></li>
  </ol>
</details>

<!-- ABOUT THE PROJECT -->
## About the project

<p align="center">
  <img src="docs/images/hero.gif" alt="Windify expanding from the notch and switching between pages" width="720">
</p>

Windify turns the notch of a MacBook into a small control center. It stays out of the way inside the notch, grows when you hover over it, and shrinks back when you leave. Swipe left and right, or use the tabs, to switch pages.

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
    <td><img src="docs/images/controls.png" alt="Controls page"><br><b>Controls</b><br>Volume and brightness (with an on-notch HUD), mic mute, keyboard lock and quick modes like Focus and keep-awake.</td>
  </tr>
  <tr>
    <td><img src="docs/images/notif.png" alt="Notifications in the notch"><br><b>Notifications</b><br>System notifications appear in the notch instead of the corner banner. Reply from the notch, and see the sender's avatar for messaging apps.</td>
    <td><img src="docs/images/lockscreen-card.png" alt="Lock screen music card"><br><b>Lock screen</b> <i>(experimental)</i><br>A glass music card on the lock screen.</td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/lockscreen-lyrics.png" alt="Full-screen artwork and synced lyrics on the lock screen" width="640"><br>
  <i>Full-screen artwork and synced lyrics mode</i>
</p>

The island is solid black by default. Settings has optional glass looks: a glass gradient, and a lens glass that bends whatever is behind the island.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Built with

* [![Swift][Swift-badge]][Swift-url]
* SwiftUI and AppKit
* Metal and QuartzCore for the glass effects
* [XcodeGen](https://github.com/yonaskolb/XcodeGen)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- GETTING STARTED -->
## Getting started

### Prerequisites

A MacBook with a notch (Apple Silicon) running macOS 26 or later. Windify only attaches to the built-in display.

### Installation

1. Open the [Releases](https://github.com/DiepTuHuy/WindiFY/releases/latest) page and download `Windify.zip`.
2. Unzip it and drag **Windify.app** into your `Applications` folder.
3. Open it. Because the app is not notarized by Apple, macOS will block the first launch:
   go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
   Or run this once in Terminal:
   ```sh
   xattr -dr com.apple.quarantine /Applications/Windify.app
   ```
4. Grant the permissions it asks for (see [Permissions](#permissions)). The app is signed ad-hoc, so macOS asks for them again after each update.

### Build from source

You need Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and CMake.

1. Install the tools
   ```sh
   brew install xcodegen cmake
   ```
2. Clone the repo with its submodule
   ```sh
   git clone --recursive https://github.com/DiepTuHuy/WindiFY.git
   cd WindiFY
   ```
3. Build the Now Playing helper
   ```sh
   cd ThirdParty/mediaremote-adapter
   mkdir -p build && cd build && cmake .. && cmake --build . && cd ../../..
   ```
4. Build the app into `dist/`
   ```sh
   ADHOC=1 scripts/package.sh
   open dist/Windify.app
   ```

To work on the code, run `xcodegen generate` in the repo root and open `Windify.xcodeproj`. Set `DEVELOPMENT_TEAM` in `project.yml` to your own Apple team first. Run the tests with:

```sh
xcodebuild test -project Windify.xcodeproj -scheme Windify -destination 'platform=macOS'
```

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- USAGE -->
## Usage

* **Open:** move the pointer to the notch. The island expands.
* **Switch pages:** swipe left or right on the island, or click a tab.
* **Shelf:** drag files toward the notch and drop them on the shelf. Drag them out again whenever you need them.
* **Clipboard:** copy something as usual and it shows up in the Clipboard page. One-time codes also pop up briefly.
* **Settings:** open them from the menu bar icon to choose the look (black or glass) and the lock screen options.

The interface text is currently partly Vietnamese.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- PERMISSIONS -->
## Permissions

| Permission | Why |
|---|---|
| Accessibility | Read notification text so it can be shown in the notch. |
| Screen Recording | Optional. Only for sender avatars in notifications and for the legacy lens fallback. |
| Calendars | Show upcoming events (asked when you open the Calendar page). |

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- ROADMAP -->
## Roadmap

- [x] Clipboard, file shelf, music with synced lyrics, timer, calendar, clock
- [x] Volume and brightness HUD, quick modes, mic mute, keyboard lock
- [x] Notifications in the notch with reply and sender avatars
- [x] Lock screen music card with glass
- [ ] Verify the lock screen on a real locked screen
- [ ] English interface (currently partly Vietnamese)
- [ ] Notarized build

Windify uses undocumented macOS behavior in a few places (notification capture, the lock screen overlay, Now Playing access, the glass layers), so a macOS update can break individual features.

See the [open issues](https://github.com/DiepTuHuy/WindiFY/issues) for known problems and requests.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- CONTRIBUTING -->
## Contributing

Contributions are welcome and make this project better for everyone.

1. Fork the project
2. Create your feature branch (`git checkout -b feature/AmazingFeature`)
3. Commit your changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the branch (`git push origin feature/AmazingFeature`)
5. Open a pull request

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- LICENSE -->
## License

Distributed under the MIT License. See [`LICENSE`](LICENSE) for more information. The `ThirdParty/mediaremote-adapter` submodule is a separate project by ungive and stays under its own license (BSD 3-Clause).

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- CONTACT -->
## Contact

Huy Diep - [@DiepTuHuy](https://github.com/DiepTuHuy)

Project link: [https://github.com/DiepTuHuy/WindiFY](https://github.com/DiepTuHuy/WindiFY)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- ACKNOWLEDGMENTS -->
## Acknowledgments

* [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) for Now Playing access
* [LRCLIB](https://lrclib.net) for synced lyrics (only the track title, artist, album and duration are sent)
* [Best-README-Template](https://github.com/othneildrew/Best-README-Template) for this README layout
* Inspired by Alcove and Canopy. Not affiliated with either.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- MARKDOWN LINKS & IMAGES -->
[release-shield]: https://img.shields.io/github/v/release/DiepTuHuy/WindiFY?style=for-the-badge
[release-url]: https://github.com/DiepTuHuy/WindiFY/releases/latest
[stars-shield]: https://img.shields.io/github/stars/DiepTuHuy/WindiFY?style=for-the-badge
[stars-url]: https://github.com/DiepTuHuy/WindiFY/stargazers
[issues-shield]: https://img.shields.io/github/issues/DiepTuHuy/WindiFY?style=for-the-badge
[issues-url]: https://github.com/DiepTuHuy/WindiFY/issues
[license-shield]: https://img.shields.io/github/license/DiepTuHuy/WindiFY?style=for-the-badge
[license-url]: https://github.com/DiepTuHuy/WindiFY/blob/main/LICENSE
[Swift-badge]: https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white
[Swift-url]: https://www.swift.org
