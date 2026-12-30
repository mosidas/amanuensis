// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Amanuensis",
  platforms: [.macOS(.v15)],
  dependencies: [
    .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.2")
  ],
  targets: [
    .executableTarget(
      name: "Amanuensis",
      dependencies: [.product(name: "Sparkle", package: "Sparkle")],
      // .app に同梱した Contents/Frameworks/Sparkle.framework を読み込む。
      linkerSettings: [
        .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
      ]),
    .testTarget(name: "AmanuensisTests", dependencies: ["Amanuensis"]),
  ]
)
