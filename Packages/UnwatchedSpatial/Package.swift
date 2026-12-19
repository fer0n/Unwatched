// swift-tools-version: 6.1
import PackageDescription

// What the visionOS player needs to show a 3D video: whether one is 3D, the stereo surface and
// the playback behind it. Builds everywhere (the app links it on every platform), but the
// pipeline and RealityKit parts only exist on visionOS.
let package = Package(
    name: "UnwatchedSpatial",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS("26.0")],
    products: [.library(name: "UnwatchedSpatial", targets: ["UnwatchedSpatial"])],
    dependencies: [
        .package(path: "../UnwatchedStereoCore"),
        .package(path: "../UnwatchedStereoPipeline")
    ],
    targets: [
        .target(name: "UnwatchedSpatial", dependencies: [
            "UnwatchedStereoCore",
            .product(name: "UnwatchedStereoPipeline", package: "UnwatchedStereoPipeline",
                     condition: .when(platforms: [.visionOS]))
        ]),
        .testTarget(name: "UnwatchedSpatialTests", dependencies: ["UnwatchedSpatial"],
                    resources: [.copy("Fixtures")])
    ]
)
