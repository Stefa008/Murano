<img src="Icons/Murano.svg" width="128" alt="Murano icon">

# Murano

A tiny web browser for macOS, built on the system WebKit. Liquid Glass on macOS 26 and later, the classic look back to Big Sur.

**Alpha.** Expect missing features and bugs.

- About 1 MB, no dependencies, Intel and Apple Silicon
- Native macOS tabs with site icons, reopened when you come back
- One bar for addresses and search (DuckDuckGo), with suggestions from your own history and favorites. Nothing you type is sent anywhere until you press Return
- New tab page with your favorites (⌘D adds a page)
- Download progress in the toolbar
- Private windows
- Two icons to choose from on first launch
- Hidden tabs go to sleep after 10 minutes to free memory
- Requires macOS 11.3 or later

Not there yet: find in page, zoom, a history window, extensions.

## Install

Open the disk image and drag Murano to Applications. The app is not notarized by Apple, so macOS blocks the first launch:

- **macOS 15 and later:** try to open it once, then go to System Settings → Privacy & Security and click **Open Anyway**.
- **macOS 11 to 14:** Control-click the app, choose **Open**, then **Open** again.

## Build

Needs the Xcode Command Line Tools with the macOS 26 SDK or later.

```bash
./build.sh
```

This runs the tests and creates `build/Murano.app` and the disk image.

## License

[MIT](LICENSE)
