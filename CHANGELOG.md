# Changelog

User-facing changes to CaskHub, newest first. The top entry becomes the GitHub
release body, and the five most recent entries become the Sparkle update dialog
notes (see `.claude/skills/release-notes`).
Releases before 0.6.4 are on the [releases page](https://github.com/alielsokary/CaskHub/releases).

## 0.11.0 — 2026-12-27

### What's New

- Added a Saved list for apps you want to try later. Click the bookmark on any app, then find it under Saved in the sidebar. Contributed by @therustyrobot
- Added an app language setting in Settings, General, so CaskHub can use a different language than your Mac
- Added the installed size to an app's info, matching the size Finder shows

### Improvements

- Improved Settings so its text follows the Text Size chosen in Appearance
- Improved the Shelf Setup page with an explanation of what a Brewfile is for

### Bug Fixes

- Fixed apps from third-party taps still offering an update after it was installed
- Fixed searching the Taps page listing every tap, including those with no match

## 0.10.2 — 2026-12-07

### What's New

- Added Spanish localization, translated by @Martino1972
- Added Turkish localization, translated by @yankikucuk

### Improvements

- Improved error messages when an install or uninstall fails because the disk is full or Homebrew folder permissions are wrong

### Bug Fixes

- Fixed install, update and uninstall failures going unseen while CaskHub was in the background or minimized. The alert now shows when you return, and the Dock icon bounces once
- Fixed uninstalling an app from an untrusted tap after Homebrew lost its record of the install. The alert now offers Trust and Uninstall
- Fixed App Store apps such as The Unarchiver showing as not installed
- Fixed the Homebrew version reading "repository)" in the status bar and Settings when Homebrew has no git checkout

## 0.10.1 — 2026-11-27

### Improvements

- Improved detection of apps installed outside Homebrew, so more of them show as installed and can be adopted instead of failing to install

### Bug Fixes

- Fixed installs and updates failing while another Homebrew process was busy, such as a Portable Ruby upgrade. CaskHub now waits for it to finish
- Fixed App Store iPhone and iPad apps running on the Mac, such as CrossPaste, showing as not installed
- Fixed Cancel reporting an error on a download, and downloads stuck connecting to the server now stop after 50 seconds
- Fixed a crash on launch when a trusted tap had thousands of casks
- Fixed a short freeze before every install, update and uninstall
- Fixed adding a tap pasted with line breaks or extra spaces

## 0.10.0 — 2026-11-16

### What's New

- Added third-party taps. Add a developer's own Homebrew tap from the new Taps page to browse, install and update its apps next to the rest
- Added Touch ID for the administrator password. Turn it on in Settings, General
- Added pinning, so a pinned app stays at its installed version and is never offered an update. Manage pins in Shelf Setup
- Added a Fonts category that lists every Homebrew font like an app
- Added an Application Directory setting in Settings, Homebrew, Paths for installing apps outside /Applications
- Added deprecated, disabled and removed casks to Installed and search, with a status that explains why Homebrew retired them

### Improvements

- Improved launch time, scrolling and typing in search, with fewer freezes
- Improved hints, which now open instantly as popovers when you hover
- Improved the Browse House Pick so it no longer changes with the sort order

### Bug Fixes

- Fixed updates failing when an app was renamed or moved after install, with a new Force Update option
- Fixed pasting into the administrator password prompt, and the prompt closing silently when Allow was clicked with an empty field
- Fixed the search clear button leaving old results on the page
- Fixed CaskHub retrying old queued analytics calls after Share anonymous usage analytics was turned off

## 0.9.3 — 2026-10-13

### Improvements

- Added a Full Disk Access row to Settings, General, Permissions
- Improved the Uninstall confirmation to explain when app data cannot be removed without Full Disk Access, with an option to uninstall and keep the data
- Added the terminal icon for more command-line tools

### Bug Fixes

- Fixed uninstalls leaving apps half-removed when Remove app data on uninstall is on and CaskHub does not have Full Disk Access
- Fixed half-uninstalled apps offering Repair & Reinstall instead of finishing the uninstall
- Fixed the welcome screen not letting you pick Light or Dark

## 0.9.2 — 2026-10-09

### Bug Fixes

- Fixed an issue where CaskHub could quit unexpectedly when the Uninstall confirmation or an error alert opened on macOS 26 and later

## 0.9.1 — 2026-10-06

### Bug Fixes

- Fixed the sort and time period menus in the toolbar showing only icons on macOS 27

## 0.9.0 — 2026-10-06

### What's New

- Added a Standard look with native macOS surfaces and Liquid Glass toolbar controls, next to Classic. Switch any time in Settings, Appearance
- Added simultaneous downloads, up to three at a time, so Update All and Brewfile imports finish sooner
- Added cancelling an install or update while it is queued or downloading
- Added a welcome tour for new installs and a What's New card after each update
- Added a separate section in Installed for apps managed outside Homebrew, with a switch in Settings, General
- Added a Refresh button to the Updates toolbar

### Improvements

- Updates with Greedy off now match what Homebrew itself lists as outdated
- Cask icons now share one size with a soft shadow, and no longer flash while scrolling
- Status bar now shows how many apps are downloading and queued during Update All and Brewfile imports
- Health and Shelf Setup buttons now match the size of catalog buttons

### Bug Fixes

- Fixed updates being offered again and again for apps Homebrew already considers up to date
- Fixed updates being offered for a version built for a different macOS version or processor
- Fixed standalone Microsoft apps such as Teams and OneDrive being claimed by the Office suite
- Fixed Excel and similar apps disappearing from Installed after updating themselves

## 0.8.3 — 2026-09-20

### What's New

- Added Russian and Traditional Chinese, contributed by @gavrilyak201360-pixel and @koala1023
- Added a GitHub Discussions link in About for questions and ideas, next to the bug report link

### Improvements

- Cask icons now share a consistent size with softer frames, and changed icons refresh on their own
- Installed versions now follow apps that update themselves, so up-to-date apps no longer show in Updates

### Bug Fixes

- Fixed cancelled installs being reported as failures
- Fixed installs that finished but hit an unrelated cleanup error being reported as failures
- Fixed apps installed through packages or under a different bundle name not being detected as installed
- Fixed Adopt and Replace recovery failing quietly when another app occupied the destination
- Fixed an unaccepted Xcode license during upgrade showing as an unknown failure, now explained with next steps
- Fixed the sidebar logo sitting too close to the top on macOS 27

## 0.8.2 — 2026-09-07

### What's New

- Added a text size slider in Settings → Appearance for Standard, 110%, and 120% text across the catalog and sidebar
- Added an optional Remove app data on uninstall setting that runs Homebrew's `--zap` to also clear the preferences, caches, and support files a cask lists

### Improvements

- Catalog cards and lists keep readable widths in smaller windows, and toolbar filters wrap onto a second row when space runs out

### Bug Fixes

- Fixed the window being forced off-screen on scaled displays by lowering the minimum window size
- Fixed apps that share a name, such as Element or Motion, being offered for the wrong cask by matching a verified bundle identity

## 0.8.1 — 2026-09-03

### What's New

- Added Ukrainian localization, translated by @Disconnecter

## 0.8.0 — 2026-08-25

### What's New

- Added the Health page: run a Homebrew checkup, update Homebrew, sync your collection, and reclaim disk space from caches, old versions, and orphaned dependencies
- Added Brewfile export and import in Shelf Setup to back up and restore your app shelf

### Improvements

- Homebrew commands now run one at a time, preventing conflicting operations
- Sidebar hides zero counts for Installed, Updates, and Adopt Apps
- Cleaner Settings window, with the icon cache now managed from the Health page

### Bug Fixes

- Fixed app adoption confirming against an outdated list of installed apps

## 0.7.1 — 2026-08-13

### What's New

- Added Homebrew path selection in Settings: Apple Silicon, Intel, or a custom location

### Improvements

- Made usage analytics and crash reporting consent independent, and search text is never collected
- Clearer Homebrew error messages, with a guided Update Homebrew fix when your Homebrew is too old to read a cask

### Bug Fixes

- Fixed adopting apps whose installed version differs from the Homebrew cask, including package-based apps like OneDrive
- Fixed cask conflicts failing with a generic error — CaskHub now names the conflicting installed cask up front
- Fixed ARM-only casks failing to install when an Intel Homebrew was selected on Apple Silicon
- Fixed search text carrying over when switching pages from the sidebar
- Fixed false hang reports while CaskHub was inactive or showing a dialog

## 0.7.0 — 2026-08-10

### What's New

- Added native macOS menus and an in-app help center
- Added Simplified Chinese localization, including localized category names
- Added a Shelf Setup page to choose which apps the Adopt scan ignores
- Added the SHA checksum to the cask info popover
- Joined the official Homebrew cask repository — install with `brew install --cask caskhub`

### Improvements

- Brought browse sections and the house pick to list view
- Added one-click recovery actions when an install conflicts with existing files

### Bug Fixes

- Fixed in-app updates downloading silently instead of showing the standard update prompt
- Fixed App Management permission shown as enabled when it was never granted
- Fixed menu actions that were intermittently disabled or did nothing
- Fixed Homebrew formula shims being flagged as externally installed CLI tools
- Fixed the squared app icon on macOS 15 and icon colors in dark theme

## 0.6.9 — 2026-08-03

### What's New

- Added an Updates tab in Settings with manual update checks and last-check status
- Added a support card in About that links straight to the issue reporter

### Improvements

- Smoother scrolling while installs and downloads are running
- Faster search with instant typing echo and quicker name sorting
- Faster app launch on large catalogs
- Long lists now load in chunks as you scroll instead of all at once
- Clearer error messages when an install or update fails
- Catalog loading retries automatically when the Homebrew server has a hiccup

### Bug Fixes

- Fixed the Update button appearing for apps Homebrew no longer considers installed
- Fixed a crash risk in the main-menu update command

## 0.6.8 — 2026-07-31

### What's New

- Catalog now refreshes automatically when you return to the app

### Improvements

- New casks appear in Recently Added as soon as Homebrew publishes them
- Recently Added now orders same-day casks by exact publish time
- Fewer UI freezes while browsing, scrolling, and during installs

### Bug Fixes

- Fixed icons for newly published casks staying hidden for up to a day

## 0.6.7 — 2026-07-29

### What's New

- Added a confirmation before Update All that shows how many apps will be updated
- Added a confirmation before quitting while Homebrew operations are running

### Improvements

- Closing the window now quits CaskHub
- App info now shows installed and last-updated dates plus category details

### Bug Fixes

- Fixed some package-installed apps with variant names not being detected as launchable

## 0.6.6 — 2026-07-26

### Improvements

- Faster and smoother catalog browsing, scrolling, and sidebar navigation
- Catalog keeps your scroll position when switching layouts
- Refined the action controls in list view

### Bug Fixes

- Fixed download status not distinguishing already-cached downloads from active ones

## 0.6.5 — 2026-07-24

### What's New

- Added live download progress with downloaded and total sizes to install, adopt, and update controls
- Added passive operation status for individual, concurrent, and Update All tasks
- Added detection and safe adoption for apps installed through the App Store, installer packages, or outside Homebrew
- Added Recently Installed sorting for installed apps and made it the default

### Improvements

- Improved Adopt and Updates ordering to default to Name A–Z
- Improved download progress with clear phase transitions, stable text, and smoother movement

### Bug Fixes

- Fixed same-named apps showing incorrect Adopt actions by resolving ownership through bundle identity
- Fixed external apps in localized or nested application folders not being recognized

## 0.6.4 — 2026-07-21

### What's New

- Update notifications now appear at launch so you can see what's new before installing
- Added a setting to turn the launch notification off and keep updates fully silent

### Bug Fixes

- Fixed Repair stopping before reinstalling when Homebrew failed during cleanup after the app was already removed
- Fixed Repair uninstalls removing unrelated dependencies
