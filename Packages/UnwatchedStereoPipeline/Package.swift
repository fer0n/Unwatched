// swift-tools-version: 6.1
import PackageDescription

// Lean stereo pipeline: own DASH/fMP4/WebM parsing, VideoToolbox for AV1/VP9/H.264, dav1d for AV1
// where the chip has no AV1 decoder, AVFoundation renderers.
//
// dav1d is VideoLAN's AV1 decoder, built from its sources by scripts/build-dav1d.sh into the
// zip of a GitHub release. To update it: bump DAV1D_VERSION there, run it, upload the zip to a
// release tagged dav1d-<version>, then change the URL and checksum below.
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
        .binaryTarget(
            name: "dav1d",
            url: "https://github.com/jdk-21/Unwatched/releases/download/dav1d-1.5.4/dav1d.xcframework.zip",
            checksum: "b05c032ae60144e50488aaddb8b76af4cb1e82f7503c7014ca7a2c01b9b77c3e"
        ),
        .testTarget(name: "UnwatchedStereoPipelineTests", dependencies: ["UnwatchedStereoPipeline"],
                    resources: [.copy("Fixtures")])
    ]
)
