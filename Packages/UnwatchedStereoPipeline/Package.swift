// swift-tools-version: 6.1
import PackageDescription

// Lean stereo pipeline: own DASH/fMP4/WebM parsing, VideoToolbox for AV1/VP9/H.264,
// AVFoundation renderers. No third-party code.
let package = Package(
    name: "UnwatchedStereoPipeline",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS("26.0")],
    products: [.library(name: "UnwatchedStereoPipeline", targets: ["UnwatchedStereoPipeline"])],
    dependencies: [
        .package(path: "../UnwatchedStereoCore")
    ],
    targets: [
        .target(name: "UnwatchedStereoPipeline", dependencies: ["UnwatchedStereoCore"]),
        .testTarget(name: "UnwatchedStereoPipelineTests", dependencies: ["UnwatchedStereoPipeline"],
                    resources: [.copy("Fixtures")])
    ]
)
