#if os(visionOS)
import AVFoundation
import RealityKit
import SwiftUI
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// The projection of a `SpatialPlayback` (VR180, 360°) all around, for an immersive space. Shows
/// nothing for a flat 3D video.
@MainActor
public struct SpatialImmersiveSurface: View {
    private let playback: SpatialPlayback
    private let onPresentationTimeout: () -> Void

    /// - Parameter onPresentationTimeout: the picture never showed up as it should, within 30 seconds.
    public init(playback: SpatialPlayback, onPresentationTimeout: @escaping () -> Void) {
        self.playback = playback
        self.onPresentationTimeout = onPresentationTimeout
    }

    public var body: some View {
        ImmersiveRendererSwitch(player: playback.player, kind: playback.kind,
                                onPresentationTimeout: onPresentationTimeout)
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
