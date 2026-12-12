#if os(visionOS)
import AVFoundation
import RealityKit
import SwiftUI
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// The projection of a `SpatialPlayback` (VR180, 360°) all around, for an immersive space, with the
/// player's controls in front: a pinch anywhere on the sphere shows or hides them. Shows nothing
/// for a flat 3D video.
@MainActor
public struct SpatialImmersiveSurface<Controls: View>: View {
    private let playback: SpatialPlayback
    private let controls: Controls
    private let onPresentationTimeout: () -> Void

    /// - Parameters:
    ///   - controls: shown on a panel in front of and below the eyes, where they were on entering.
    ///   - onPresentationTimeout: the picture never showed up as it should, within 30 seconds.
    public init(playback: SpatialPlayback, onPresentationTimeout: @escaping () -> Void,
                @ViewBuilder controls: () -> Controls) {
        self.playback = playback
        self.controls = controls()
        self.onPresentationTimeout = onPresentationTimeout
    }

    public var body: some View {
        ZStack {
            ImmersiveRendererSwitch(player: playback.player, kind: playback.kind,
                                    onPresentationTimeout: onPresentationTimeout)
            ImmersiveControls(controls: controls)
        }
    }
}

/// The controls on a panel, and a sphere just inside the video that takes the pinches. Apart from
/// the video, so that a new renderer doesn't move them.
@MainActor
private struct ImmersiveControls<Controls: View>: View {
    let controls: Controls
    @State private var anchor = AnchorEntity(.head, trackingMode: .once)
    @State private var tapTarget = Entity()
    @State private var showsControls = true

    private static var controlsID: String { "controls" }
    /// Where the panel is, from the eyes on entering, in metres: low enough to look over.
    private static var controlsPosition: SIMD3<Float> { [0, -0.45, -1.1] }
    /// Tilted back to face the eyes.
    private static var controlsTilt: Float { -0.35 }
    /// Inside the video's sphere (20 m) and its cover (18 m), around everything else.
    private static var tapRadius: Float { 17 }

    var body: some View {
        RealityView { content, attachments in
            tapTarget.components.set(CollisionComponent(shapes: [.generateSphere(radius: Self.tapRadius)]))
            tapTarget.components.set(InputTargetComponent())
            anchor.addChild(tapTarget)
            if let panel = attachments.entity(for: Self.controlsID) {
                panel.position = Self.controlsPosition
                panel.orientation = simd_quatf(angle: Self.controlsTilt, axis: [1, 0, 0])
                anchor.addChild(panel)
            }
            content.add(anchor)
        } update: { _, attachments in
            attachments.entity(for: Self.controlsID)?.isEnabled = showsControls
        } attachments: {
            Attachment(id: Self.controlsID) {
                controls
            }
        }
        .gesture(SpatialTapGesture().targetedToEntity(tapTarget).onEnded { _ in
            withAnimation { showsControls.toggle() }
        })
        .onDisappear {
            anchor.children.removeAll()
            anchor.removeFromParent()
        }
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
    @State private var anchor = AnchorEntity(.head, trackingMode: .once)
    @State private var cover = ProjectionMeshEntity.cover(radius: Self.radius * 0.9)
    @State private var controller: VideoPlaybackController?
    @State private var gate = StereoPresentationGate()
    @State private var bindingToken: Int?
    @State private var bindingStartedAt: ContinuousClock.Instant?

    /// Far enough that the room never cuts into it; the picture is at infinity either way.
    private static let radius: Float = 20

    var body: some View {
        RealityView { content in
            // the window's surface had the renderer: a fresh one replaces this view
            guard await player.claimVideoRenderer(renderer) else { return }
            // centred on the head once, at the start: turning the head looks around, it doesn't
            // drag the video along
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
        .task(id: bindingToken) { await watchReadiness() }
        .onChange(of: player.isOpening) { _, opening in
            if opening {
                gate.stop()
                bindingToken = nil
            }
        }
        .onDisappear {
            gate.stop()
            bindingToken = nil
            bindingStartedAt = nil
            player.releaseVideoTarget(renderer)
            controller = nil
            anchor.children.removeAll()
            anchor.removeFromParent()
        }
    }

    private func bind() {
        player.bindVideoTarget(renderer)
        bindingStartedAt = ContinuousClock.now
        bindingToken = gate.begin()
    }

    private func watchReadiness() async {
        guard let bindingToken, let bindingStartedAt else { return }
        let clock = ContinuousClock()
        while !Task.isCancelled, player.videoRenderer === renderer {
            let imageSize = controller?.currentImageSize ?? .zero
            let readiness = StereoPresentationGate.Readiness(
                initialSamplesReady: !player.isOpening && !player.isInterrupted,
                isStereo: packing == nil || controller?.currentViewingMode == .stereo,
                imageWidth: imageSize.width, imageHeight: imageSize.height
            )
            switch gate.update(readiness, elapsed: bindingStartedAt.duration(to: clock.now), token: bindingToken) {
            case .none, .reveal: break
            case .timeout:
                onPresentationTimeout()
                return
            }
            do {
                try await clock.sleep(for: gate.state == .revealed ? .milliseconds(300) : .milliseconds(50))
            } catch { return }
        }
    }
}
#endif
