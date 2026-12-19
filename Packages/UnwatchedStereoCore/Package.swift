// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "UnwatchedStereoCore",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS("26.0")],
    products: [.library(name: "UnwatchedStereoCore", targets: ["UnwatchedStereoCore"])],
    targets: [
        .target(name: "UnwatchedStereoCore"),
        .testTarget(name: "UnwatchedStereoCoreTests", dependencies: ["UnwatchedStereoCore"],
                    resources: [.copy("Fixtures")])
    ]
)
