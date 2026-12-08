<div align="center">
  <img src="Assets/AppIcon.png" alt="SpaceScope app icon" width="128">
  <h1>SpaceScope</h1>
  <p><strong>See what's taking up space on your Mac.</strong></p>
  <p>A native storage analyzer and developer cleanup utility for macOS.</p>
  <p>
    <a href="https://github.com/sayedather/SpaceScope/releases"><img alt="Releases" src="https://img.shields.io/github/v/release/sayedather/SpaceScope?label=release"></a>
    <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-333333">
    <img alt="Swift" src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white">
    <img alt="Architecture" src="https://img.shields.io/badge/architecture-Apple%20Silicon%20%7C%20Intel-4576b8">
  </p>
  <p><a href="https://github.com/sayedather/SpaceScope/releases">Downloads</a> · <a href="#build-from-source">Build from source</a> · <a href="#features">Features</a> · <a href="https://github.com/sayedather/SpaceScope/issues">Report an issue</a></p>
  <p>A SmartHub Project · Developed by <a href="https://www.atherakber.com">Syed Ather</a></p>
</div>

## Overview

SpaceScope brings the visual approach of disk analyzers such as WinDirStat and GrandPerspective to a native SwiftUI application. It helps you understand where your storage goes, explore large folders and files, and selectively remove unnecessary development caches without relying on a collection of Terminal commands.

Built with Swift, SwiftUI and native macOS frameworks, with no third-party Swift package dependencies. SpaceScope supports both Intel and Apple Silicon Macs.

## Features

### Storage explorer

- Interactive, proportional treemap and folder navigation.
- Scan the Mac's Data volume, home directory, custom folders and external drives.
- View allocated and logical file sizes, search results and the largest 100 files.
- Background scanning, progress reporting and cancellation.
- Reveal items in Finder, copy paths and inspect skipped locations.
- Export scan results as CSV or paginated PDF.

### Developer Cleanup Center

| Tool | Capabilities |
| --- | --- |
| Xcode | Identify DerivedData, caches, device logs and individual iOS DeviceSupport versions. |
| iOS simulators | List devices and runtimes, inspect storage, create, shut down, erase or delete devices; remove unavailable devices. |
| Android SDK / NDK | Inspect installed SDK packages and their sizes, install or uninstall packages using `sdkmanager`. |
| Gradle | Find cached dependencies and downloaded Gradle distributions. |
| Flutter | Discover projects and identify generated build files, Dart tool output and project Gradle caches. |
| Additional caches | Inspect CocoaPods, npm and Dart Pub caches. |
| Docker | Inspect local Docker storage; selectively prune dangling images and build caches. |
| Cleanup history | Review successful, skipped and failed operations, with export support. |

### More ways to manage storage

- **Duplicate finder:** full SHA-256 hashing for same-size files, with retained-copy verification before moving a duplicate to Trash.
- **Old installers and archives:** locate DMG, ZIP, PKG, XIP and ISO files by age and minimum size.
- **APFS snapshots:** read-only APFS and Time Machine snapshot inspection.
- **Storage history:** compare completed scans of the same root to identify growth over time (up to 200 saved scans).
- **Menu bar monitor:** see available disk space while SpaceScope is running.
- **Low-storage alerts:** opt in to notifications and choose your own free-space threshold.
- **Preferences:** configure scan history, cleanup behavior, menu bar visibility and update checks.
- **GitHub updates:** optional automatic checks for stable releases, with manual download and installation.

## Requirements

| | Requirement |
| --- | --- |
| Operating system | macOS 14 Sonoma or later |
| Processor | Intel (x86_64) or Apple Silicon (arm64) |
| Running a compiled release | Xcode is not required |
| Building from source | Xcode 15 or newer, with Swift 5.9 or newer |
| Optional integrations | Xcode for simulator actions; Android SDK command-line tools and Java for Android package management; Docker CLI and a running local engine for Docker operations |

## Installation

When a compiled installer is available, download the appropriate DMG from [GitHub Releases](https://github.com/sayedather/SpaceScope/releases), open it, and drag **SpaceScope.app** into **Applications**. Quit any existing instance before replacing it.

If no installer has been published yet, build from source using the steps below. Public installers should be Developer ID signed and notarized; local source builds use ad-hoc signing by default.

### Full Disk Access

For broader scan coverage, open **System Settings → Privacy & Security → Full Disk Access**, add SpaceScope.app, enable access and restart the app. This is optional; you can start by scanning ordinary accessible folders. Some protected paths may still be skipped. Do not disable System Integrity Protection (SIP).

## Build from source

```bash
git clone https://github.com/sayedather/SpaceScope.git
cd SpaceScope
chmod +x build-app.sh build-dmg.sh
swift test
./build-app.sh
```

The build script compiles, packages, signs and opens the application. The generated bundle is located at:

```text
dist/SpaceScope.app
```

To install the locally built app, quit SpaceScope and drag the bundle from `dist/` into Applications using Finder. To develop in Xcode, use `open Package.swift`.

Other build options:

```bash
./build-app.sh --no-launch
./build-app.sh --universal --no-launch
```

## Build a DMG installer

```bash
./build-dmg.sh              # Current Mac architecture
./build-dmg.sh --universal  # Intel and Apple Silicon
```

The DMG and SHA-256 checksum are written to `dist/`. To publish a trusted distribution build, configure your Apple Developer ID Application certificate and a notarization keychain profile first, then run:

```bash
SIGN_IDENTITY='Developer ID Application: YOUR NAME (TEAMID)' \
NOTARY_PROFILE='YOUR_NOTARY_KEYCHAIN_PROFILE' \
./build-dmg.sh --universal
```

The script supports signing, hardened runtime, notarization and stapling. Never commit signing keys, passwords, or notarization credentials. The included GitHub Actions workflow runs tests and builds a test DMG artifact when a version tag is pushed or the workflow is manually triggered. It does not publish or notarize public releases automatically.

## Safety and privacy

SpaceScope is designed to make storage cleanup explicit and reviewable.

- No files are selected for automatic deletion. Review exact paths and confirm operations.
- Moving cache files to Trash is the default; optional permanent deletion requires explicit permission and confirmation. Simulator erase/delete and package uninstall are irreversible native operations.
- The developer cleaner avoids automatic cleanup of source files, Xcode archives, signing certificates and user settings. It rechecks candidates before cleanup.
- Child symbolic links are not followed during scans; repeated hard links are skipped. Cleanup estimates are not a guarantee of recovered space.
- APFS snapshot inspection is read-only. Docker volume and container pruning are not offered.
- Scan history, cleanup history and preferences stay local. Optional update checks request release metadata from GitHub; they do not upload storage scans or cleanup records.
- Review reports before sharing: they may contain private file and folder paths.

Stop active development builds before cleaning and retain backups of important data. Files in Trash continue occupying storage until removed. APFS snapshots, clones, purgeable space and protected directories can cause measured sizes to differ from actual available space. SpaceScope does not bypass macOS security protections.

## Project structure

```text
SpaceScope/
├── Assets/                  # Application icon (PNG, SVG, ICNS)
├── Sources/
│   ├── SpaceCore/           # Scanner, treemap and maintenance logic
│   └── SpaceScope/          # Native SwiftUI application
├── Tests/SpaceCoreTests/    # Automated core tests
├── .github/workflows/       # macOS build workflow
├── Package.swift
├── Info.plist
├── build-app.sh
├── build-dmg.sh
├── TESTING.md
└── README.md
```

## Development and releases

Run `swift test` before committing changes. See [TESTING.md](TESTING.md) for the native macOS smoke-test checklist, including scan accuracy, disposable cleanup targets, updates, reports and installer validation.

Current source version: **2.1.0**. This version introduces settings, opt-in update checks, low-storage notifications, PDF/CSV exports, cleanup history and DMG packaging. Core tests have been run; native integration tests and installer verification for this release should be completed on macOS before publishing binaries.

To make a stable update discoverable, publish a GitHub Release with a version tag such as `v2.1.0` and attach the verified installer and checksum. The default update repository is `sayedather/SpaceScope`. The app checks release metadata, and users install new versions manually.

## Feedback

Found a bug or have a feature suggestion? Please open a [GitHub issue](https://github.com/sayedather/SpaceScope/issues) with the SpaceScope version, macOS version, Mac architecture and steps to reproduce. Remove personal paths, credentials and sensitive information from logs before posting.

## Author

**Syed Ather**  
Website: [www.atherakber.com](https://www.atherakber.com)  
GitHub: [@sayedather](https://github.com/sayedather)

**A SmartHub Project**  
© 2026–2027 Syed Ather.

