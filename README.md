<img src="Icons/Murano.svg" width="128" alt="Murano icon">

# Murano

A tiny web browser for macOS, built on the system WebKit. Liquid Glass on macOS 26 and later, the classic look back to Big Sur.

**Alpha.** Expect missing features and bugs.

- Under 1 MB, no dependencies, Intel and Apple Silicon
- Native macOS tabs, one bar for addresses and search (DuckDuckGo)
- Private windows
- Two icons to choose from on first launch
- Hidden tabs go to sleep after 10 minutes to free memory
- Requires macOS 11.3 or later

Not there yet: bookmarks, history, find in page, zoom, download progress, restoring tabs after quitting.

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
