# Folderium

[![Build](https://github.com/abdullahguch/folderium/actions/workflows/build.yml/badge.svg)](https://github.com/abdullahguch/folderium/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Folderium is an open-source, native macOS dual-pane file manager built with Swift and SwiftUI.
It focuses on fast local file operations, remote server browsing (FTPS / FTP / SFTP), and zero telemetry.

![Folderium Dark Mode](Folderium%20Screenshots/screenshot-dark.png)

## Download

Prebuilt `.dmg` releases are available on the [GitHub Releases](https://github.com/abdullahguch/folderium/releases) page.

## Highlights

- Dual-pane file browsing with independent navigation per pane
- Explorer-style familiarity mode (toggle in app settings)
- Quick Access sidebar with favorites, recent folders, mounted drives, and saved remote servers
- Remote connections: FTPS (Explicit & Implicit), FTP, and SFTP with Site Manager, FileZilla XML import, transfer queue, and macOS Keychain storage
- Explorer-like navigation controls per pane (Back, Forward, Up, path bar)
- Multi-window support (`Cmd + N` creates a new window)
- File operations: copy, move, delete, move to Trash, create file/folder, rename
- File conflict dialogs for copy/move/drop (`Replace`, `Keep Both`, `Skip`)
- Keyboard convenience: `F2` rename for selected item
- Search features: local filename search, regex search, file-content search, Spotlight search
  - Includes token filters in pane search such as `ext:`, `type:`, `size>`, `size<`
- Archive support with system tools:
  - Create: ZIP, TAR, GZIP, BZIP2
  - Extract/List: ZIP, TAR, GZIP, BZIP2
  - 7Z/RAR/ISO/CAB/LZH currently return unsupported
- Terminal integration:
  - Open current folder directly in macOS Terminal
- Privacy-first by design: local operations only, no analytics in the app

## Requirements

- macOS 14.0+
- Xcode 15+ (for local development)

## Quick Start

```bash
git clone https://github.com/abdullahguch/folderium.git
cd folderium/Folderium\ App
open Folderium.xcodeproj
```

Then run in Xcode with `Cmd + R`.

## Build From CLI

```bash
cd "Folderium App"
xcodebuild -project Folderium.xcodeproj -scheme Folderium -configuration Debug build
```

## Project Scripts

- Verify project/build health:

  ```bash
  cd "Folderium App"
  ./scripts/verify_build.sh
  ```

- Build distributable DMG:

  ```bash
  cd "Folderium App"
  ./scripts/build_dmg.sh
  ```

## Project Structure

```text
folderium/
├── Folderium App/
│   ├── Folderium/
│   │   ├── FolderiumApp.swift
│   │   ├── ContentView.swift
│   │   ├── DualPaneView.swift
│   │   ├── RemoteBrowserViews.swift
│   │   └── Managers/
│   │       ├── FileManager.swift
│   │       ├── RemoteConnectionManager.swift
│   │       ├── ArchiveManager.swift
│   │       ├── SearchManager.swift
│   │       └── TerminalManager.swift
│   ├── Folderium.xcodeproj
│   ├── scripts/
│   └── folderium.svg
├── Folderium Screenshots/
├── Folderium Website/
├── .github/workflows/build.yml
├── README.md
└── CONTRIBUTING.md
```

## Architecture Overview

- `FolderiumApp.swift`: app entry, window behavior, command menu integration
- `ContentView.swift`: top-level layout (dual-pane area + preview pane)
- `DualPaneView.swift`: core file browser UI/state and pane interactions
- `RemoteBrowserViews.swift`: Site Manager, Quickconnect bar, remote browser pane, and transfer queue UI
- `Managers/FileManager.swift`: local filesystem operations
- `Managers/RemoteConnectionManager.swift`: FTPS/FTP/SFTP operations, FileZilla XML import, and Keychain password store
- `Managers/ArchiveManager.swift`: archive create/extract/list using macOS CLI tools
- `Managers/SearchManager.swift`: local, content, and Spotlight search
- `Managers/TerminalManager.swift`: native Terminal launch integration

## Contributing

Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a PR.

## License

MIT — see [LICENSE](LICENSE).
