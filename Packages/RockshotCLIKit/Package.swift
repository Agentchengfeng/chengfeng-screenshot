// swift-tools-version: 6.0
import PackageDescription

// RockshotCLIKit — the `rockshot` command line client and its wire contract.
//
// Target split, and why:
// - RockshotCLIProtocol is Foundation-only. Rockshot.app links it to serve the
//   socket, so it must never pull in the client or ArgumentParser.
// - RockshotCLIClient owns the socket connection and finding/launching the app.
// - RockshotCLICore is the ArgumentParser command tree, kept as a library so it
//   is testable without an executable.
// - rockshot-dev is a development-only executable (`swift run rockshot-dev …`).
//   The shipped binary is the RockshotCLI Xcode target embedded in
//   Rockshot.app/Contents/Helpers.

let package = Package(
  name: "RockshotCLIKit",
  platforms: [.macOS(.v13)],
  products: [
    .library(name: "RockshotCLIProtocol", targets: ["RockshotCLIProtocol"]),
    .library(name: "RockshotCLIClient", targets: ["RockshotCLIClient"]),
    .library(name: "RockshotCLICore", targets: ["RockshotCLICore"]),
    .library(name: "RockshotMeasureCore", targets: ["RockshotMeasureCore"]),
    .executable(name: "rockshot-dev", targets: ["RockshotCLIDev"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
  ],
  targets: [
    .target(name: "RockshotCLIProtocol"),
    // Pixel edge measurement shared by the app (Screen Ruler, Annotate Measure) and the CLI
    // (`rockshot measure`). Foundation, CoreGraphics and ImageIO only.
    .target(name: "RockshotMeasureCore"),
    .target(
      name: "RockshotCLIClient",
      dependencies: ["RockshotCLIProtocol"]
    ),
    .target(
      name: "RockshotCLICore",
      dependencies: [
        "RockshotCLIClient",
        "RockshotCLIProtocol",
        "RockshotMeasureCore",
        .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ]
    ),
    .executableTarget(
      name: "RockshotCLIDev",
      dependencies: ["RockshotCLICore"]
    ),
    .testTarget(
      name: "RockshotCLIProtocolTests",
      dependencies: ["RockshotCLIProtocol"]
    ),
    .testTarget(
      name: "RockshotMeasureCoreTests",
      dependencies: ["RockshotMeasureCore"]
    ),
    .testTarget(
      name: "RockshotCLICoreTests",
      dependencies: ["RockshotCLICore", "RockshotCLIClient", "RockshotCLIProtocol", "RockshotMeasureCore"]
    ),
  ]
)
