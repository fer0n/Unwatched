#if os(visionOS)
import AVFoundation
import RealityKit
import SwiftUI
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// What the video is shown on, behind the portal.
public enum SurfaceProjection: Equatable, Sendable {
    /// A flat screen with the eye's shape, just behind the window.
    case flat(eyeAspectRatio: Double)
    /// The stream's projection mesh (VR180, 360°) around the window, as if the window looked out
    /// into it.
    case mesh(ProjectionMesh, packing: StereoPacking?)
}

/// The video of a `LeanStereoPlayer`, seen through a portal the size of the view.
///
/// Nothing of it shares a depth with the window: in the window's plane it z-fought with what the
/// window draws there (the player's black background, the size of the video) and flickered. The
/// portal sits just in front of the window, the video just behind it, in the portal's world. The
/// portal also cuts the video's edges, with rounded corners: the window's own rounding doesn't
/// reach RealityKit content.
///
/// Stays covered in black until visionOS really shows it in stereo: before that `VideoMaterial`
/// shows the packed double picture to both eyes. A mono projection only waits for its picture.
@MainActor
public struct StereoVideoSurface: View {
    @ObservedObject private var player: LeanStereoPlayer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let renderer: AVSampleBufferVideoRenderer
    private let projection: SurfaceProjection
    private let cornerRadius: CGFloat
    private let caption: AnyView?
    private let onPresentationTimeout: () -> Void
    @State private var portal = Entity()
    @State private var world = Entity()
    @State private var screen = Entity()
    @State private var controller: VideoPlaybackController?
    @State private var gate = StereoPresentationGate()
    @State private var surfaceMetrics = StereoSurfaceMetrics()
    @State private var portalShape = PortalShapeAnimation()
    @State private var frameUpdates: EventSubscription?
    @State private var bindingToken: Int?
    @State private var bindingStartedAt: ContinuousClock.Instant?

    /// How far in front of the window the portal is, in metres: enough to never share a depth with
    /// it, little enough not to be seen as standing out.
    private static let portalLift: Float = 0.0005
    /// How far behind the window the video is, in metres.
    private static let screenDepth: Float = 0.003
    /// The video is this much larger than the portal, so looking in at an angle doesn't show its
    /// edge; what's left over is cut off by the portal.
    private static let overscan: Float = 1.01
    /// Radius of a projection mesh around the window, in metres: far enough to look out into.
    private static let meshRadius: Float = 3

    private static let captionID = "caption"
    /// The caption's box, in points: as wide as the surface less the margins, tall enough for a few
    /// lines, the text at its bottom. One size whatever the text, so nothing ever cuts it off.
    private static let captionMargin: CGFloat = 40
    private static let captionBottom: CGFloat = 28
    private static let captionHeight: CGFloat = 240
    /// In front of the portal, in metres.
    private static let captionLift: Float = 0.001

    /// - Parameters:
    ///   - cornerRadius: of the portal, in points, as the player's other surfaces have.
    ///   - caption: subtitles, at the bottom just in front of the portal.
    ///   - onPresentationTimeout: stereo never showed up within 30 seconds.
    public init(player: LeanStereoPlayer, renderer: AVSampleBufferVideoRenderer, projection: SurfaceProjection,
                cornerRadius: CGFloat = 0, caption: AnyView? = nil, onPresentationTimeout: @escaping () -> Void) {
        self.player = player
        self.renderer = renderer
        self.projection = projection
        self.cornerRadius = cornerRadius
        self.caption = caption
        self.onPresentationTimeout = onPresentationTimeout
    }

    private var needsStereo: Bool {
        switch projection {
        case .flat: true
        case let .mesh(_, packing): packing != nil
        }
    }

    private var eyeAspectRatio: Double? {
        switch projection {
        case let .flat(eyeAspectRatio): eyeAspectRatio
        case .mesh: nil
        }
    }

    private var isCovered: Bool { gate.state != .revealed || player.isOpening }

    public var body: some View {
        GeometryReader3D { geometry in
            RealityView { content, attachments in
                // back from the immersive space, which had the renderer: a fresh one replaces this view
                guard await player.claimVideoRenderer(renderer) else { return }
                world.components.set(WorldComponent())
                world.addChild(screen)
                switch projection {
                case .flat: makeScreen()
                case let .mesh(mesh, packing): makeMesh(mesh, packing: packing)
                }
                portal.components.set(PortalComponent(target: world))
                content.add(world)
                content.add(portal)
                // Size and corners change at once, while the window moves to them: follow frame by
                // frame, from the moment either changes.
                frameUpdates = content.subscribe(to: SceneEvents.Update.self) { [portalShape, portal, screen] event in
                    MainActor.assumeIsolated {
                        guard let shape = portalShape.advance(by: event.deltaTime) else { return }
                        Self.build(shape, portal: portal, screen: screen)
                    }
                }
                layout(content, geometry: geometry)
                placeCaption(content, attachments: attachments, geometry: geometry)
                bind()
            } update: { content, attachments in
                layout(content, geometry: geometry)
                placeCaption(content, attachments: attachments, geometry: geometry)
            } attachments: {
                if let caption {
                    Attachment(id: Self.captionID) {
                        caption
                            .frame(width: max(0, geometry.size.width - 2 * Self.captionMargin),
                                   height: Self.captionHeight, alignment: .bottom)
                            .allowsHitTesting(false)
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .frame(depth: 0)
        // RealityKit keeps rendering behind the cover: the renderer has to be bound before the
        // pipeline delivers its first samples. Never hide the target itself.
        .overlay {
            Color.black
                .overlay { ProgressView().tint(.white) }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .inFrontOfStereoSurface()
                .opacity(isCovered ? 1 : 0)
                .transaction { transaction in
                    if isCovered { transaction.disablesAnimations = true }
                }
                .accessibilityHidden(!isCovered)
        }
        .allowsHitTesting(false)
        .task(id: bindingToken) { await watchReadiness() }
        .onChange(of: player.isOpening) { _, opening in
            if opening {
                // a reload is replacing this renderer; its late signals must not uncover anything
                gate.stop()
                bindingToken = nil
            }
        }
        .onDisappear {
            frameUpdates?.cancel()
            frameUpdates = nil
            gate.stop()
            bindingToken = nil
            bindingStartedAt = nil
            player.releaseVideoTarget(renderer)
            controller = nil
            screen.components.remove(ModelComponent.self)
            screen.children.removeAll()
            world.children.removeAll()
            world.removeFromParent()
            portal.components.remove(PortalComponent.self)
            portal.removeFromParent()
        }
    }

    /// The video on a plane the size of the portal, which follows it (`build`).
    private func makeScreen() {
        var material = VideoMaterial(videoRenderer: renderer)
        material.controller.preferredViewingMode = .stereo
        material.faceCulling = .none
        controller = material.controller
        screen.components.set(ModelComponent(mesh: .generatePlane(width: 1, height: 1), materials: [material]))
        // seen through the gap a steep angle opens between the video and the portal's edge
        let backdrop = ModelEntity(mesh: .generatePlane(width: 1, height: 1),
                                   materials: [UnlitMaterial(color: .black)])
        backdrop.position.z = -0.001
        backdrop.scale = SIMD3(repeating: 1.5)
        screen.addChild(backdrop)
    }

    /// The video on the projection mesh, centred on the window and the same size whatever the
    /// window's: a larger window shows more of it.
    private func makeMesh(_ mesh: ProjectionMesh, packing: StereoPacking?) {
        guard let (entity, controller) = try? ProjectionMeshEntity.make(mesh, renderer: renderer, packing: packing)
        else { return }
        entity.scale = SIMD3(repeating: Self.meshRadius)
        world.addChild(entity)
        self.controller = controller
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
            let surfaceSize = surfaceMetrics.size
            let readiness = StereoPresentationGate.Readiness(
                // `open` returns only once audio and video have their first samples
                initialSamplesReady: !player.isOpening && !player.isInterrupted,
                isStereo: !needsStereo || controller?.currentViewingMode == .stereo,
                imageWidth: imageSize.width, imageHeight: imageSize.height,
                surfaceWidth: surfaceSize.width, surfaceHeight: surfaceSize.height,
                eyeAspectRatio: eyeAspectRatio
            )
            var nextGate = gate
            switch nextGate.update(readiness, elapsed: bindingStartedAt.duration(to: clock.now), token: bindingToken) {
            case .none: break
            case .reveal:
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { gate = nextGate }
                return
            case .timeout:
                gate = nextGate
                onPresentationTimeout()
                return
            }
            do {
                try await clock.sleep(for: .milliseconds(50))
            } catch { return }
        }
    }

    private func layout(_ content: RealityViewContent, geometry: GeometryProxy3D) {
        let bounds = content.convert(geometry.frame(in: .local), from: .local, to: .scene)
        let width = bounds.extents.x, height = bounds.extents.y
        surfaceMetrics.size = CGSize(width: CGFloat(width), height: CGFloat(height))
        let usable = width.isFinite && height.isFinite && width > 0 && height > 0 && geometry.size.width > 0
        portal.isEnabled = usable
        guard usable else { return }
        // The RealityView's origin is the middle of its frame; the converted centre is not reliable.
        portal.position = SIMD3(0, 0, Self.portalLift)
        world.position = .zero
        screen.position = SIMD3(0, 0, -Self.screenDepth)
        let metresPerPoint = width / Float(geometry.size.width)
        let corner = min(Float(cornerRadius) * metresPerPoint, min(width, height) / 2)
        if let shape = portalShape.retarget(SIMD3(width, height, corner), animated: !reduceMotion) {
            Self.build(shape, portal: portal, screen: screen)
        }
    }

    /// The caption's box at the bottom of the surface, just in front of the portal.
    private func placeCaption(_ content: RealityViewContent, attachments: RealityViewAttachments,
                              geometry: GeometryProxy3D) {
        guard let entity = attachments.entity(for: Self.captionID) else { return }
        if entity.parent == nil { content.add(entity) }
        let bounds = content.convert(geometry.frame(in: .local), from: .local, to: .scene)
        let height = bounds.extents.y
        guard height.isFinite, height > 0, geometry.size.height > 0 else { return }
        let metresPerPoint = height / Float(geometry.size.height)
        let centreFromBottom = Float(Self.captionBottom + Self.captionHeight / 2) * metresPerPoint
        entity.position = SIMD3(0, -height / 2 + centreFromBottom, Self.portalLift + Self.captionLift)
    }

    /// The plane at the given size, so its rounded corners stay round, and the video behind it.
    private static func build(_ shape: SIMD3<Float>, portal: Entity, screen: Entity) {
        let mesh = MeshResource.generatePlane(width: shape.x, height: shape.y, cornerRadius: shape.z)
        if var model = portal.components[ModelComponent.self] {
            model.mesh = mesh
            portal.components.set(model)
        } else {
            portal.components.set(ModelComponent(mesh: mesh, materials: [PortalMaterial()]))
        }
        screen.scale = SIMD3(shape.x * overscan, shape.y * overscan, 1)
    }
}

extension View {
    /// The portal stands just in front of the window, so what the window draws over the surface
    /// has to stand further out.
    public func inFrontOfStereoSurface() -> some View {
        offset(z: 2)
    }
}
#endif
