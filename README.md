<p align="center"><img src="Icons/Murano.svg" width="128" alt="Murano icon"></p>
<h1 align="center">Murano</h1>
<p align="center">A tiny web browser for macOS, built on the system WebKit.<br>Liquid Glass on macOS 26 and later, the classic look back to Big Sur.</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Screenshots/start-dark.png">
  <img src="Screenshots/start-light.png" alt="A new tab with the Murano logo, a glass search field and favorite sites">
</picture>

**Beta.** Expect some bugs. It has been tested on macOS 15, 26 and 27, but not yet on 11 to 14. If you have one of those, please [tell how it goes](https://github.com/Stefa008/Murano/issues/new?template=report.yml).

## What it does

- **Small.** About 1 MB, no dependencies, Intel and Apple Silicon.
- **Tabs.** Native macOS tabs with site icons. Hidden ones go to sleep to free memory, and they all come back when you reopen the app.
- **One bar for everything.** Addresses, search and suggestions from your own history and favorites. Nothing you type is sent anywhere until you press Return.
- **Private.** Blocks common ads and trackers, with a switch for each site. Private windows forget their history and cookies when closed. History stays on your Mac.
- **Your favorites.** Import them from any browser, rename and reorder them, export them.
- **The rest of a browser.** History, saving pages, opening files, downloads with progress, find on page, zoom remembered for each site, printing, sharing, reopening closed tabs, Web Inspector.
- **Five languages.** English, Italian, French, German and Spanish, following your Mac.
- **Your choice.** Search engine, download folder, tab sleep, start-up and one of two app icons.

![The Venetian glass article on Wikipedia, with find on page open](Screenshots/page.png)

<img src="Screenshots/settings.png" width="480" alt="The Settings window">

Once a day Murano asks GitHub whether there is a new version, and tells you. It sends nothing about you, and you can turn it off in Settings.

Not there: extensions, saved passwords, passkeys and sync.

## Shortcuts

| Keys | Action | Keys | Action |
|---|---|---|---|
| ⌘T | New tab | ⌘D | Add to favorites |
| ⇧⌘T | Reopen closed tab | ⌘Y | History |
| ⌘N / ⇧⌘N | New window / private window | ⌘F | Find on page |
| ⌘L | Address bar | ⌘+ / ⌘− / ⌘0 | Zoom |
| ⌘1 … ⌘9 | Go to tab | ⌘-click | Open link in a background tab |
| ⌘S / ⌘O | Save page / open file | ⌥⌘B | Show favorites |
| ⇧⌘C | Copy address | ⌘, | Settings |

## Install

Needs macOS 11.3 or later. Open the disk image and drag Murano to Applications. The app is not notarized by Apple, so macOS blocks the first launch:

- **macOS 15 and later:** try to open it once, then go to System Settings → Privacy & Security and click **Open Anyway**.
- **macOS 11 to 14:** Control-click the app, choose **Open**, then **Open** again.

## Build

Needs the Xcode Command Line Tools with the macOS 26 SDK or later.

```bash
./build.sh
```

This runs the tests and creates `build/Murano.app` and the disk image.

## Translate

Copy a folder in `Languages`, for example `it.lproj` to `pt.lproj`, and translate the right-hand side of each line. Add the new language to the list in `Tests/main.swift`, so the build tells you if a text is missing.

## License

[MIT](LICENSE). The page screenshot shows [Venetian glass](https://en.wikipedia.org/wiki/Venetian_glass) from Wikipedia, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Site icons belong to their owners.
