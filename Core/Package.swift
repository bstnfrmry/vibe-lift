// swift-tools-version: 6.0
import PackageDescription

let package = Package(name: "LiftCore", platforms: [.iOS("26.0"), .macOS(.v15)],
                      products: [.library(name: "LiftCore", targets: ["LiftCore"])],
                      targets: [.target(name: "LiftCore"), .testTarget(name: "LiftCoreTests", dependencies: ["LiftCore"])],
                      swiftLanguageModes: [.v5])
