## License

Windify is released under the **PolyForm Noncommercial License 1.0.0**. Personal and other non-commercial use is free. Commercial use (selling the app or a modified version, or using it in a business) needs permission from the author.

## Install

1. Download `Windify.zip`, unzip it and drag **Windify.app** to `Applications`.
2. The app is signed ad-hoc (not notarized by Apple), so the first launch is blocked. Either right-click the app and choose **Open**, or run:
   `xattr -dr com.apple.quarantine /Applications/Windify.app`
   On recent macOS you may instead need **System Settings → Privacy & Security → Open Anyway**.
3. Grant **Accessibility** (and **Screen Recording** if you use the lens glass effect). Because the signature is ad-hoc, macOS treats each update as a new app, so you have to grant these permissions again after every update.

Requires a MacBook with a notch (Apple Silicon) on macOS 26 or later.

The glass effect uses private QuartzCore APIs (macOS 26 or later); if they are unavailable the app falls back to the older glass.

## Changes
