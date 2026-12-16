// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RedactKit",
    platforms: [.macOS(.v14)],
    products: [.library(name: "RedactKit", targets: ["RedactKit"])],
    targets: [
        .target(name: "RedactKit"),
        .testTarget(name: "RedactKitTests", dependencies: ["RedactKit"]),
    ]
)
