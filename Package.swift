// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "DoToday",
  platforms: [.macOS(.v14)],
  dependencies: [.package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")],
  targets: [
    .target(name: "VaultKit", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
    .executableTarget(name: "DoToday", dependencies: ["VaultKit"]),
    .testTarget(name: "VaultKitTests", dependencies: ["VaultKit"]),
    .testTarget(name: "DoTodayTests", dependencies: ["DoToday", "VaultKit"]),
  ]
)
