// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TravelKit",
    platforms: [.iOS("26.0"), .macOS(.v15)],
    products: [.library(name: "TravelKit", targets: ["TravelKit"])],
    targets: [
        .target(name: "TravelKit"),
        .testTarget(name: "TravelKitTests", dependencies: ["TravelKit"], resources: [.copy("Fixtures")]),
    ]
)
