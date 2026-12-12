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

/// The controls on a panel with a bar to move it by, and a shell just inside the video that takes
/// the pinches. Apart from the video, so that a new renderer doesn't move them.
@MainActor
private struct ImmersiveControls<Controls: View>: View {
    let controls: Controls
    @State private var anchor = AnchorEntity(.head, trackingMode: .once)
    /// The panel and its bar, turned towards the eyes wherever it is.
    @State private var panel = Entity()
    @State private var grabber = ControlsParts.grabber()
    @State private var tapTarget = Entity()
    @State private var showsControls = true
    /// From where the bar was taken to the panel's centre, while it's dragged.
    @State private var dragOffset: SIMD3<Float>?

    private static var controlsID: String { "controls" }
    /// Where the panel is, from the eyes on entering, in metres: low enough to look over.
    private static var startPosition: SIMD3<Float> { [0, -0.45, -1.1] }
    /// Inside the video's sphere (20 m) and its cover (18 m), around everything else.
    private static var tapRadius: Float { 17 }

    var body: some View {
        RealityView { content, attachments in
            // Hollow: a solid sphere around the head would be the first thing every look hits,
            // the controls included.
            if let shell = try? await ControlsParts.shell(radius: Self.tapRadius) {
                tapTarget.components.set(CollisionComponent(shapes: [shell], isStatic: true))
                tapTarget.components.set(InputTargetComponent())
            }
            anchor.addChild(tapTarget)
            if let controls = attachments.entity(for: Self.controlsID) {
                panel.addChild(controls)
                let bounds = controls.visualBounds(relativeTo: panel)
                grabber.position = [0, bounds.min.y - 0.03, 0]
            }
            panel.addChild(grabber)
            place(at: Self.startPosition)
            anchor.addChild(panel)
            content.add(anchor)
        } update: { _, _ in
            panel.isEnabled = showsControls
        } attachments: {
            Attachment(id: Self.controlsID) {
                controls
            }
        }
        .gesture(SpatialTapGesture().targetedToEntity(tapTarget).onEnded { _ in
            withAnimation { showsControls.toggle() }
        })
        .gesture(DragGesture().targetedToEntity(grabber).onChanged { value in
            let location = value.convert(value.location3D, from: .local, to: anchor)
            let offset = dragOffset ?? panel.position - location
            dragOffset = offset
            place(at: location + offset)
        }.onEnded { _ in
            dragOffset = nil
        })
        .onDisappear {
            anchor.children.removeAll()
            anchor.removeFromParent()
        }
    }

    /// At `position`, facing where the eyes were on entering.
    private func place(at position: SIMD3<Float>) {
        panel.look(at: .zero, from: position, relativeTo: anchor, forward: .positiveZ)
    }
}

/// The controls' entities, apart from the generic view.
@MainActor
private enum ControlsParts {
    /// A bar like a window's, to move the panel by.
    static func grabber() -> ModelEntity {
        var material = UnlitMaterial(color: .white)
        material.blending = .transparent(opacity: 0.6)
        let grabber = ModelEntity(mesh: .generateBox(width: 0.1, height: 0.012, depth: 0.004, cornerRadius: 0.006),
                                  materials: [material])
        // larger than the bar, so that it's easy to catch
        grabber.components.set(CollisionComponent(shapes: [.generateBox(width: 0.16, height: 0.05, depth: 0.02)]))
        grabber.components.set(InputTargetComponent())
        grabber.components.set(HoverEffectComponent())
        return grabber
    }

    /// A sphere's surface, its triangles facing both ways, so that a look from inside hits it.
    static func shell(radius: Float) async throws -> ShapeResource {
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
