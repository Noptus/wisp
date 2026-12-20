// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "WhisperMouse",
  platforms: [.macOS(.v14)],
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: [])
  ],
  targets: [
    .executableTarget(
      name: "Wisp", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])
  ], swiftLanguageModes: [.v5]
)
