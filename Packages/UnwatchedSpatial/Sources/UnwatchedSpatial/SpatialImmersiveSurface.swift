#if os(visionOS)
import AVFoundation
import RealityKit
import SwiftUI
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// The projection of a `SpatialPlayback` (VR180, 360°) all around, for an immersive space. A pinch
/// anywhere on it is reported (`onPinch`), for the app to show or hide its controls. Shows nothing
/// for a flat 3D video.
@MainActor
public struct SpatialImmersiveSurface: View {
    private let playback: SpatialPlayback
    private let onPinch: () -> Void
    private let onPresentationTimeout: () -> Void

    /// - Parameters:
    ///   - onPinch: a pinch anywhere on the sphere, outside other content.
    ///   - onPresentationTimeout: the picture never showed up as it should, within 30 seconds.
    public init(playback: SpatialPlayback, onPinch: @escaping () -> Void,
                onPresentationTimeout: @escaping () -> Void) {
        self.playback = playback
        self.onPinch = onPinch
        self.onPresentationTimeout = onPresentationTimeout
    }

    public var body: some View {
        ZStack {
            ImmersiveRendererSwitch(player: playback.player, kind: playback.kind,
                                    onPresentationTimeout: onPresentationTimeout)
            PinchShell(onPinch: onPinch)
        }
    }
}

/// A shell just inside the video that takes the pinches. Apart from the video, so that a new
/// renderer doesn't replace it.
@MainActor
private struct PinchShell: View {
    let onPinch: () -> Void
    @State private var shell = Entity()

    /// Inside the video's sphere (20 m) and its cover (18 m), around everything else.
    private static let radius: Float = 17

    var body: some View {
        RealityView { content in
            // Hollow: a solid sphere around the head would be the first thing every look hits,
            // the app's own windows included.
            if let shape = try? await Self.makeShape(radius: Self.radius) {
                shell.components.set(CollisionComponent(shapes: [shape], isStatic: true))
                shell.components.set(InputTargetComponent())
            }
            content.add(shell)
        }
        .gesture(SpatialTapGesture().targetedToEntity(shell).onEnded { _ in onPinch() })
        .onDisappear { shell.removeFromParent() }
    }

    /// A sphere's surface, its triangles facing both ways, so that a look from inside hits it.
    private static func makeShape(radius: Float) async throws -> ShapeResource {
        let rings = 16, segments = 32
        var positions: [SIMD3<Float>] = []
        for ring in 0...rings {
            let polar = Float.pi * Float(ring) / Float(rings)
            for segment in 0...segments {
                let azimuth = 2 * Float.pi * Float(segment) / Float(segments)
                positions.append(radius * [sin(polar) * cos(azimuth), cos(polar), sin(polar) * sin(azimuth)])
            }
        }
        var faces: [UInt16] = []
        let row = segments + 1
        for ring in 0..<rings {
            for segment in 0..<segments {
                let corner = UInt16(ring * row + segment), below = corner + UInt16(row)
                faces += [corner, below, corner + 1, corner + 1, below, below + 1]
                faces += [corner, corner + 1, below, corner + 1, below + 1, below]
            }
        }
        return try await ShapeResource.generateStaticMesh(positions: positions, faceIndices: faces)
    }
}

@MainActor
private struct ImmersiveRendererSwitch: View {
    @ObservedObject var player: LeanStereoPlayer
    let kind: StereoContentKind
    let onPresentationTimeout: () -> Void

    var body: some View {
        if kind == .immersive, let renderer = player.videoRenderer, let layout = player.layout, let mesh = layout.mesh {
            SurroundingMesh(player: player, renderer: renderer, mesh: mesh, packing: layout.packing,
                            onPresentationTimeout: onPresentationTimeout)
                .id(ObjectIdentifier(renderer))
        } else {
            RealityView { _ in }
        }
    }
}

/// The mesh around the head, black inside until the picture shows as it should.
@MainActor
private struct SurroundingMesh: View {
    @ObservedObject var player: LeanStereoPlayer
    let renderer: AVSampleBufferVideoRenderer
    let mesh: ProjectionMesh
    let packing: StereoPacking?
    let onPresentationTimeout: () -> Void
    /// In the immersive space's own coordinates: level, and its front is the system's, the one
    /// the sound is anchored to (`.front`) and that recentering moves. Anchored to the head
    /// instead, the video's front was wherever the eyes pointed on entering, tilt included.
    @State private var anchor = Entity()
    @State private var cover = ProjectionMeshEntity.cover(radius: Self.radius * 0.9)
    @State private var controller: VideoPlaybackController?
    @State private var gate = StereoPresentationGate()
    @State private var bindingToken: Int?
    @Environment(\.scenePhase) private var scenePhase

    /// Far enough that the room never cuts into it; the picture is at infinity either way.
    private static let radius: Float = 20
    /// The centre, at about the eyes' height: the space's origin is on the floor. Off by a few
    /// decimetres at 20 m, the horizon moves by less than a degree.
    private static let eyeHeight: Float = 1.4

    var body: some View {
        RealityView { content in
            // the window's surface had the renderer: a fresh one replaces this view
            guard await player.claimVideoRenderer(renderer) else { return }
            anchor.position = [0, Self.eyeHeight, 0]
            if let (entity, controller) = try? ProjectionMeshEntity.make(mesh, renderer: renderer, packing: packing) {
                entity.scale = SIMD3(repeating: Self.radius)
                anchor.addChild(entity)
                self.controller = controller
            }
            anchor.addChild(cover)
            content.add(anchor)
            bind()
        } update: { _ in
            cover.isEnabled = gate.state != .revealed || player.isOpening
        }
        .task(id: ReadinessWatch(token: bindingToken, isActive: scenePhase == .active)) { await watchReadiness() }
        .onChange(of: player.isOpening) { _, opening in
            if opening {
                gate.stop()
                bindingToken = nil
            }
        }
        .onDisappear {
            gate.stop()
            bindingToken = nil
            player.releaseVideoTarget(renderer)
            controller = nil
            anchor.children.removeAll()
            anchor.removeFromParent()
        }
    }

    private func bind() {
        player.bindVideoTarget(renderer)
        bindingToken = gate.begin()
    }

    private func watchReadiness() async {
        guard let bindingToken else { return }
        let isActive = scenePhase == .active
        var waited = Duration.zero
        while !Task.isCancelled, player.videoRenderer === renderer {
            let imageSize = controller?.currentImageSize ?? .zero
            let readiness = StereoPresentationGate.Readiness(
                initialSamplesReady: !player.isOpening && !player.isInterrupted,
                isStereo: packing == nil || controller?.currentViewingMode == .stereo,
                imageWidth: imageSize.width, imageHeight: imageSize.height
            )
            switch gate.update(readiness, elapsed: waited, token: bindingToken) {
            case .none: break
            case .reveal: return
            case .timeout:
                onPresentationTimeout()
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch { return }
            if isActive, readiness.initialSamplesReady { waited += .milliseconds(50) }
        }
    }
}
#endif
