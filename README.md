# Voffice for Mac

The native macOS app of [Voffice](https://github.com/vishesh0x/voffice-android), the private office suite:
documents, spreadsheets, presentations and PDFs, all on the Mac, with no account and no network.

- **Swift and AppKit**, with SwiftUI where it is strong (the Library, the inspector). Each file is an `NSDocument`
  (Versions, title-bar rename, native tabs). macOS 14 or later, Apple silicon and Intel.
- **All format and document logic is in Rust**, in [voffice-core](https://github.com/vishesh0x/voffice-core) (the
  `voffice-core/` submodule), through its UniFFI Swift binding. This repository holds only screens, drawing and the
  Mac glue.
- The design follows the Voffice Mac design guide (paper, ink and one vermilion accent; Paper Mono and Atkinson
  Hyperlegible Next in app-drawn content; the system font in the chrome).

## Layout

| Path | Holds |
|---|---|
| `App/` | The app: life cycle and menus (`Support/`), the Library, the document window frame, one folder per file kind |
| `Packages/VofficeKit/` | Swift package: `VofficeCore` (generated binding of the core) and `VofficeKit` (file kinds, reading and writing through the core, document text, slide drawing) with tests |
| `scripts/build-core.sh` | Builds the core for Apple silicon and Intel and makes the XCFramework and the Swift binding |
| `project.yml` | XcodeGen description of the Xcode project (the `.xcodeproj` is generated, not committed) |
| `tools/make-icon.py` | Draws the app icon from `docs/brand/voffice-mark.svg` |

## Build

Needs Xcode, [rustup](https://rustup.rs) and XcodeGen (`brew install xcodegen`).

```
git clone --recursive https://github.com/vishesh0x/voffice-mac
cd voffice-mac
make core       # or: make core-debug (faster)
make test       # VofficeKit tests against the core's file corpus
make open       # generates Voffice.xcodeproj and opens it in Xcode
```

CI (GitHub Actions, macOS runner) builds the core, runs the VofficeKit tests and builds the app on every push.

## Licence

Apache-2.0. Fonts: Paper Mono and Atkinson Hyperlegible Next, SIL Open Font License (`docs/licenses/`).
