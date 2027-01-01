# CaskHub

<p align="center">
  <a href="https://github.com/alielsokary/CaskHub/actions/workflows/tests.yml"><img src="https://github.com/alielsokary/CaskHub/actions/workflows/tests.yml/badge.svg?branch=develop" alt="Tests"></a>
  <a href="https://app.codacy.com/gh/alielsokary/CaskHub/dashboard?utm_source=gh&amp;utm_medium=referral&amp;utm_content=&amp;utm_campaign=Badge_grade"><img src="https://app.codacy.com/project/badge/Grade/b2d4203ef8724bc0a2265af613ac29c9" alt="Codacy Badge"></a>
  <a href="https://codecov.io/gh/alielsokary/CaskHub"><img src="https://codecov.io/gh/alielsokary/CaskHub/branch/develop/graph/badge.svg" alt="codecov"></a>
  <a href="https://github.com/alielsokary/CaskHub/releases/latest"><img src="https://img.shields.io/badge/macOS-15.6%2B-blue" alt="macOS"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
  <a href="https://github.com/alielsokary/CaskHub/releases"><img src="https://img.shields.io/github/downloads/alielsokary/CaskHub/total" alt="Downloads"></a>
  <a href="https://github.com/alielsokary/CaskHub/releases/latest"><img src="https://img.shields.io/github/v/release/alielsokary/CaskHub" alt="Latest release"></a>
</p>

<p align="center">
  <a href="https://trendshift.io/repositories/87516?utm_source=repository-badge&amp;utm_medium=badge&amp;utm_campaign=badge-repository-87516" target="_blank" rel="noopener noreferrer"><img src="https://trendshift.io/api/badge/repositories/87516" alt="alielsokary%2FCaskHub | Trendshift" width="250" height="55"/></a>
</p>

<p align="center">
  <img width="850" height="250" alt="caskHub-banner-dark" src="https://github.com/user-attachments/assets/6ffcaa74-7015-4c66-94d6-814813a09c04" />
</p>

**A native macOS app store for Homebrew casks.** Browse, search, install, update, and uninstall thousands of Mac apps distributed through [Homebrew](https://brew.sh) - with original app icons extracted from the source, categories, popularity charts, and one-click actions, all in a clean SwiftUI interface.

CaskHub is 100% free and open source, no subscription, no premium tier, no ads, nothing.

<p align="center">
  <img width="1476" height="998" alt="caskhub-dark" src="https://github.com/user-attachments/assets/f834776d-e6bb-470f-a78a-8d7956ab2901" />
</p>

## Install

<a href="https://github.com/alielsokary/CaskHub/releases/download/0.11.0/CaskHub-0.11.0.zip"><img src=".github/assets/download-for-macos.png" alt="Download app for macOS" width="194"></a>

Or install with Homebrew:

```bash
brew install --cask caskhub
```

## Features

### Discover

- **Browse** - curated shelves under a hand-picked House Pick
- **Featured** - the top 100 casks ranked by install popularity
- **Top Charts** - most-installed casks with a 30 / 90 / 365-day analytics window
- **Recently Added** - casks newly published to Homebrew in the last 30-90 days
- **Categories** - every cask classified into browsable categories, including Fonts
- **Search** - instant search (⌘F) across names, tokens, and descriptions, including deprecated and disabled casks
- **Third-party taps** - add taps and browse their casks next to Homebrew's own

### Manage

- **Install / Update / Uninstall** with live progress, up to three downloads at once, cancellable while queued or downloading
- **Pin casks** to skip their updates
- **Adopt Apps** - bring apps you installed outside Homebrew (a downloaded DMG, another store) under brew management with one click, keeping the app in place
- **Guided Homebrew setup** - walks you through installing Homebrew if it's missing, supports custom installation paths, and picks the native prefix on both Apple Silicon and Intel
- **Smart update detection** - matches what `brew outdated` reports, with Greedy mode for self-updating apps
- **Installed library** - everything in your Caskroom, including command-line installs, apps managed outside Homebrew, and retired casks
- **Shelf Setup** - export your casks to a Brewfile, or import one on a new Mac
- **Health** - checks your Homebrew and Command Line Tools setup and shows disk usage
- **Native password prompts** - admin rights through a native macOS dialog, with optional Touch ID

### Polish

- Standard look with native surfaces and Liquid Glass controls, or Classic
- Grid and list views, flexible sorting, light/dark/system themes
- Bundled category data, so browsing never blocks on the network
- **Built-in app updates** via [Sparkle](https://sparkle-project.org)

## How It Works

CaskHub talks to Homebrew on three levels:

1. **Catalog & analytics** come from the public [Homebrew API](https://formulae.brew.sh) (`/api/cask.json` and install analytics). No Homebrew installation is required just to browse.
2. **Installed-app detection** reads install receipts directly from your Caskroom (`$HOMEBREW_PREFIX/Caskroom`) - fast, and no shelling out needed.
3. **Installs, updates, and uninstalls** run through your real `brew` binary, so everything CaskHub does stays fully compatible with the command line. Anything you install in CaskHub can be managed with `brew`, and vice versa.

Categories, first-seen dates, and original app icons are produced by the companion [CaskFlow](https://github.com/alielsokary/CaskFlow) pipeline and consumed via its GitHub Releases. A bundled snapshot ships inside the app, so none of it blocks launch or requires connectivity.

## Requirements

- **macOS 15.6** or later
- **[Homebrew](https://brew.sh)** - required for installing, updating, and uninstalling casks (browsing works without it)

## Architecture

- **SwiftUI + MVVM** with `@Observable` view models and `@MainActor` isolation
- **Layered Homebrew services** - immutable domain values, coordinators for state, and infrastructure behind protocols at real I/O seams, injected for tests
- **Two-tier icon caching** (memory + disk)
- **Minimal dependencies** - three focused packages: [Sparkle](https://sparkle-project.org) for app updates, [Sentry](https://sentry.io) for crash reporting and usage metrics, and [TelemetryDeck](https://telemetrydeck.com) for session and acquisition analytics

## Building from Source

Prefer building it yourself? You'll need Xcode 26 or later:

```bash
git clone https://github.com/alielsokary/CaskHub.git
cd CaskHub
brew install swiftlint
open CaskHub.xcodeproj
```

Select the **CaskHub** scheme and run (⌘R). Xcode resolves the Swift package dependencies ([Sparkle](https://github.com/sparkle-project/Sparkle), [Sentry](https://github.com/getsentry/sentry-cocoa), and [TelemetryDeck](https://github.com/TelemetryDeck/SwiftSDK)) automatically.

### Testing & CI

Tests run with XCTest on pull requests to `master` and `develop`, and on pushes to `develop`, with coverage reported to Codecov and static analysis by Codacy. A release-freshness check on PRs to `master` ensures the bundled category data is up to date with the latest CaskFlow release.

```bash
xcodebuild test -project CaskHub.xcodeproj -scheme CaskHub -destination 'platform=macOS'
```

## 🌎 Localization

CaskHub speaks your language. Currently available in:

- 🇬🇧 **English**
- 🇨🇳 **简体中文 (Simplified Chinese)** - translated by [@carty900-jpg](https://github.com/carty900-jpg)
- 🇨🇳 **繁體中文 (Traditional Chinese)** - translated by [@koala1023](https://github.com/koala1023)
- 🇷🇺 **Русский (Russian)** - translated by [@gavrilyak201360-pixel](https://github.com/gavrilyak201360-pixel)
- 🇺🇦 **Українська (Ukrainian)** - translated by [@Disconnecter](https://github.com/Disconnecter)
- 🇹🇷 **Türkçe (Turkish)** - translated by [@yankikucuk](https://github.com/yankikucuk)
- 🇪🇸 **Español (Spanish)** - translated by [@Martino1972](https://github.com/Martino1972)
- 🇧🇷 **Português do Brasil (Brazilian Portuguese)** - translated by [@Rod-Rod93](https://github.com/Rod-Rod93)

macOS picks the language automatically from your system preferences; a per-app override is available under **System Settings → General → Language & Region → Applications**.

Want CaskHub in your language? Translations live in a single [String Catalog](CaskHub/Resources/Localizable.xcstrings) - open an issue or PR to add yours.

## Privacy & Analytics

CaskHub sends anonymous usage metrics, crash reports, and technical diagnostics through [Sentry](https://sentry.io) to find and fix stability issues. [TelemetryDeck](https://telemetrydeck.com) receives only anonymous session and new-install signals for acquisition and retention reporting.

You can opt out of everything at any time in **Settings → Privacy**.

## Contributing

Bug fixes, features, translations, and [bug reports or ideas](https://github.com/alielsokary/CaskHub/issues/new/choose) are all welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request; all PRs target `develop`.

## Acknowledgements

- [CaskFlow](https://github.com/alielsokary/CaskFlow) - the data pipeline behind CaskHub's categories, Recently Added dates, and app icons
- [Homebrew](https://brew.sh) - the package manager CaskHub is built on

## License

CaskHub is released under the [MIT License](LICENSE).
