# Development

Set up Rockshot for local development and run it from source.

## Prerequisites

- macOS 13.0+
- Xcode 15.0+
- Command Line Tools: `xcode-select --install`

## Clone the repository

```bash
git clone https://github.com/joeseesun/rockshot.git
cd Rockshot
```

## Open in Xcode

```bash
open Rockshot.xcodeproj
```

Build and run with `Cmd+R`.

## Build from the terminal

```bash
xcodebuild -project Rockshot.xcodeproj \
  -scheme Rockshot \
  -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" \
  build
```

Output: `~/Library/Developer/Xcode/DerivedData/Rockshot-*/Build/Products/Debug/Rockshot.app`

## Run the app

Rockshot is developed and tested with one app: `/Applications/Rockshot.app`
(`ai.qiaomu.rockshot`). There is no separate `Rockshot Debug` app to launch.

```bash
./scripts/install_local.sh
```

The script builds Release with the Developer ID certificate, backs up the
installed app to `.build/app-backups/`, replaces it and relaunches it. The same
bundle ID and signature keep Screen Recording and other Privacy grants valid.
`scripts/build_and_run.sh` now forwards to this script.

`xcodebuild test` still builds a Debug test host in `.build/test-derived-data`.
Under XCTest the app builds no UI and registers no hotkeys. Delete that host
after the run.

## Run tests

Unit tests live in `RockshotTests/`, a peer folder of `Rockshot/`. Keep XCTest files
there so they belong to the `RockshotTests` target instead of the app target.

```bash
xcodebuild test \
  -project Rockshot.xcodeproj \
  -scheme Rockshot \
  -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)"
```

The shared `Rockshot` scheme uses `Rockshot.xctestplan`, which includes the
`RockshotTests` target for command-line runs and Xcode editor gutter test runs.

Tests that require real macOS privacy permissions or hardware devices are kept
out of the default flow. To run the real microphone smoke test locally, grant
Microphone access first, then run:

```bash
ROCKSHOT_RUN_MICROPHONE_INTEGRATION=1 xcodebuild test -project Rockshot.xcodeproj -scheme Rockshot -configuration Debug -only-testing:RockshotTests/MicrophoneAudioCapturerTests/testMicrophoneAudioCapturerStartStopRealMicrophoneIntegration
```

## Render SwiftUI components to a PNG

`PermissionRowSnapshotRenderTests` renders the real `PermissionRow` states through
`ImageRenderer` and writes `/tmp/rockshot-permission-rows.png`. It is useful for checking
layout of an onboarding component without launching the app (handy when a debug instance is
already running and a second one would contend for global shortcuts).

Note `xcodebuild` does not forward shell environment variables to the test process — the
`TEST_RUNNER_` prefix is required:

```bash
TEST_RUNNER_ROCKSHOT_RENDER_PERMISSION_ROWS=1 xcodebuild test -project Rockshot.xcodeproj -scheme Rockshot -configuration Debug -only-testing:RockshotTests/PermissionRowSnapshotRenderTests
```

It is skipped without that variable, and it asserts nothing — it is a visual-inspection
tool, not a regression test. Colors are not faithful: `ImageRenderer` does not resolve the
dynamic `NSColor`s in `VSDesignSystem.Colors` to their dark-appearance values, so treat the
output as a geometry and layout check only.

## Related docs

- For archive, export, and DMG packaging commands, see [BUILD.md](BUILD.md).
- For release and appcast workflow, see [RELEASES.md](RELEASES.md).
