# Manual Build Guide

Build Rockshot from source on your local machine.

> If you only need first-time local setup and a basic debug run, start with [DEVELOPMENT.md](DEVELOPMENT.md).

## Prerequisites

- macOS 13.0+
- Xcode 15.0+
- Command Line Tools: `xcode-select --install`

## Quick Build (Xcode)

```bash
open Rockshot.xcodeproj
```

Press ⌘R to build and run.

## Regenerate App Icon Assets

After editing `Rockshot/RockshotIcon.icon` in Icon Composer, regenerate the padded macOS asset catalog before building a release:

```bash
brew install imagemagick # one-time dependency if magick is missing
scripts/generate-app-icon-assets.sh
```

The script renders the `.icon` package with Icon Composer's bundled `ictool`, then centers the rendered artwork in an 832 × 832 px box on a 1024 × 1024 px transparent canvas. This preserves the Icon Composer artwork while keeping Finder/Dock margins consistent with other macOS apps.

If you only have a manually exported Icon Composer PNG, use:

```bash
scripts/generate-app-icon-assets.sh --source-png /path/to/IconComposerExport.png
```

For other projects, copy `scripts/generate-icon-composer-appiconset.sh` and run it directly:

```bash
./generate-icon-composer-appiconset.sh /path/to/MyIcon.icon
```

By default it writes `AppIcon.appiconset` next to the input `.icon` package. To target an existing asset catalog:

```bash
./generate-icon-composer-appiconset.sh /path/to/MyIcon.icon \
  --appiconset /path/to/Assets.xcassets/AppIcon.appiconset
```

## Command Line Build

### Development Build

```bash
xcodebuild -project Rockshot.xcodeproj \
  -scheme Rockshot \
  -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" \
  build
```

Output: `~/Library/Developer/Xcode/DerivedData/Rockshot-*/Build/Products/Debug/Rockshot.app`

### Release Build (Unsigned)

```bash
xcodebuild -project Rockshot.xcodeproj \
  -scheme Rockshot \
  -configuration Release \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build
```

`CODE_SIGNING_ALLOWED=NO` is required: with an empty identity alone, Xcode refuses to sign the embedded `rockshot` Command Line Tool target ("An empty code signing identity is not valid…").

### Release Archive (Signed)

Requires Apple Developer account.

```bash
# 1. Create archive
xcodebuild -project Rockshot.xcodeproj \
  -scheme Rockshot \
  -configuration Release \
  archive -archivePath Rockshot.xcarchive

# 2. Export app bundle
xcodebuild -exportArchive \
  -archivePath Rockshot.xcarchive \
  -exportPath ./exported_app \
  -exportOptionsPlist ExportOptions.plist
```

### The `rockshot` command line tool

The app embeds the CLI built by the `RockshotCLI` target (Command Line Tool, product `rockshot`, module `RockshotCLIMain`, sources in `RockshotCLI/` plus the local package `Packages/RockshotCLIKit`). The app target depends on it and its **Embed Command Line Tool** Copy Files phase places it at `Rockshot.app/Contents/Helpers/rockshot` (Code Sign On Copy). `SKIP_INSTALL = YES` keeps the archive a plain app archive; `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` match the app so `scripts/bump-version.sh` updates both.

- Manual signing (release workflow, `scripts/dry-run-release.sh`, `scripts/test-update-local.sh`) is inside-out without `--deep`, so the helper is signed **after Sparkle and before the app**: `codesign --force --sign "$SIGN_IDENTITY" -o runtime $TIMESTAMP_FLAG "Rockshot.app/Contents/Helpers/rockshot"` (`test-update-local.sh` uses its self-signed identity and `--timestamp=none`). The release verify step checks the helper's Team ID and hardened runtime.
- Package tests run without Xcode: `swift test --package-path Packages/RockshotCLIKit` (CI runs it before the Xcode tests).
- Usage, packaging and PATH: [CLI.md](CLI.md).

### Create DMG

After exporting, create distributable DMG:

```bash
# Using create-dmg (brew install create-dmg)
create-dmg \
  --volname "Rockshot" \
  --background "assets/dmg-background.tiff" \
  --window-size 660 440 \
  --icon-size 120 \
  --text-size 12 \
  --icon "Rockshot.app" 180 150 \
  --app-drop-link 480 150 \
  --no-internet-enable \
  "Rockshot.dmg" \
  "./exported_app/Rockshot.app"
```

## Build Locations

| Build Type | Location |
|------------|----------|
| Debug | `DerivedData/Rockshot-*/Build/Products/Debug/` |
| Release | `DerivedData/Rockshot-*/Build/Products/Release/` |
| Archive | `./Rockshot.xcarchive` |
| Export | `./exported_app/Rockshot.app` |

## Troubleshooting

### "archive not found" Error

You used `build` instead of `archive`. The `build` command outputs to DerivedData, not `.xcarchive`.

```bash
# Wrong
xcodebuild ... build
xcodebuild -exportArchive -archivePath Rockshot.xcarchive ...  # Fails!

# Correct
xcodebuild ... archive -archivePath Rockshot.xcarchive
xcodebuild -exportArchive -archivePath Rockshot.xcarchive ...  # Works!
```

### Code Signing Issues

For local testing without signing:

```bash
xcodebuild ... CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO build
```

### Clean Build

```bash
xcodebuild -project Rockshot.xcodeproj -scheme Rockshot clean
rm -rf ~/Library/Developer/Xcode/DerivedData/Rockshot-*
```
