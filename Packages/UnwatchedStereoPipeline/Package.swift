// swift-tools-version: 6.1
import PackageDescription

// Lean stereo pipeline: own DASH/fMP4/WebM parsing, VideoToolbox for AV1/VP9/H.264, dav1d for AV1
// where the chip has no AV1 decoder, AVFoundation renderers.
//
// dav1d is VideoLAN's AV1 decoder, built from its sources by scripts/build-dav1d.sh into
// dav1d.xcframework next to this file. To update it: bump DAV1D_VERSION there, run it and
// copy its COPYING into Unwatched/Spatial/Dav1dLicense.swift.
let package = Package(
    name: "UnwatchedStereoPipeline",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS("26.0")],
    products: [.library(name: "UnwatchedStereoPipeline", targets: ["UnwatchedStereoPipeline"])],
    dependencies: [
        .package(path: "../UnwatchedStereoCore")
    ],
    targets: [
        .target(name: "UnwatchedStereoPipeline", dependencies: [
            "UnwatchedStereoCore",
            "dav1d"
        ]),
        .binaryTarget(name: "dav1d", path: "dav1d.xcframework"),
        .testTarget(name: "UnwatchedStereoPipelineTests", dependencies: ["UnwatchedStereoPipeline"],
                    resources: [.copy("Fixtures")])
    ]
)
