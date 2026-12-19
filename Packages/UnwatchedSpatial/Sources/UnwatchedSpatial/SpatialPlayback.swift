#if os(visionOS)
import Foundation
import SwiftUI
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// One 3D or VR video's playback: the best stream this device decodes in real time, and the next
/// codec at the same position when one fails. The app drives it like any other engine.
@MainActor
public final class SpatialPlayback {
    public let player = LeanStereoPlayer()
    public let session: StereoPlaybackSession
    /// Frame-packed 3D on a flat surface, or a projection (VR180, 360°) to look into.
    public let kind: StereoContentKind

    public init(kind: StereoContentKind = .frameCompatible) {
        self.kind = kind
        session = StereoPlaybackSession(backend: PipelineBackend(player: player))
    }

    /// Plays what the video offers: `.immersive` as a projection, anything else as flat 3D.
    public convenience init(for availability: SpatialAvailability) {
        self.init(kind: availability == .immersive ? .immersive : .frameCompatible)
    }

    /// A projection (VR180, 360°), which can also be shown all around (`SpatialImmersiveSurface`).
    public var isImmersive: Bool { kind == .immersive }

    /// - Parameters:
    ///   - maxHeight: the quality setting's cap on one eye's short side, 0 for none.
    ///   - response: the raw VISIONOS player response; its stream URLs expire after hours.
    public func start(videoID: String, startAt: Double, shouldPlay: Bool, maxHeight: Int = 0,
                      response: @escaping @Sendable () async throws -> Data) {
        session.start(videoID: videoID, kind: kind, budget: .leanPipeline.capped(at: maxHeight), startAt: startAt,
                      shouldPlay: shouldPlay, response: response)
    }

    public func play() { session.play() }
    public func pause() { session.pause() }
    public func seek(to seconds: Double) { session.seek(to: seconds) }
    public func stop() { session.stop() }

    public var rate: Float {
        get { player.rate }
        set { player.rate = newValue }
    }

    public var position: Double { player.position }

    public var duration: Double? { player.duration }

    public var phase: StereoPlaybackSession.Phase { session.phase }

    /// Width over height of one eye's picture on the flat surface, once a stream is chosen; nil for
    /// a projection, which has no flat shape.
    public var eyeAspectRatio: Double? { kind == .frameCompatible ? session.plan?.aspectRatio : nil }

    /// The audio session was interrupted (a call, Siri): the pipeline paused and won't resume itself.
    public var isInterrupted: Bool { player.isInterrupted }

    /// Which codec and decoder play, for logs.
    public var summary: String {
        guard let plan = session.plan else { return "no stream" }
        return "\(plan.codec.rawValue) \(plan.video.width)x\(plan.video.height), \(player.decoderName)"
    }

    /// Hands what the pipeline noticed to the session: a failure moves on to the next codec, the end
    /// of the stream ends it. Call it regularly while playing.
    public func forwardPlayerState() {
        let isLoaded = session.phase == .playing || session.phase == .paused
        // a failure seen while loading belongs to the stream being replaced
        if isLoaded, let failure = player.failure {
            session.reportPlaybackFailure(failure, at: player.position)
        } else if player.hasEnded {
            session.reportPlaybackEnded()
        }
    }
}

/// The video of a `SpatialPlayback` in the window: black until a stream is open, then the 3D
/// surface, or the projection seen through the window.
@MainActor
public struct SpatialPlaybackSurface: View {
    private let playback: SpatialPlayback
    private let cornerRadius: CGFloat
    private let isShownImmersive: Bool
    private let caption: AnyView?
    private let onPresentationTimeout: () -> Void

    /// - Parameters:
    ///   - cornerRadius: in points.
    ///   - caption: subtitles, at the bottom of the surface just in front of it.
    ///   - isShownImmersive: the immersive space shows the projection (`SpatialImmersiveSurface`);
    ///     the window stays black meanwhile, a renderer feeds one surface at a time.
    ///   - onPresentationTimeout: stereo never showed up; see `StereoVideoSurface`.
    public init(playback: SpatialPlayback, cornerRadius: CGFloat = 0, isShownImmersive: Bool = false,
                caption: AnyView? = nil, onPresentationTimeout: @escaping () -> Void) {
        self.playback = playback
        self.cornerRadius = cornerRadius
        self.isShownImmersive = isShownImmersive
        self.caption = caption
        self.onPresentationTimeout = onPresentationTimeout
    }

    public var body: some View {
        RendererSwitch(player: playback.player, kind: playback.kind, eyeAspectRatio: playback.eyeAspectRatio,
                       cornerRadius: cornerRadius, isShownImmersive: isShownImmersive, caption: caption,
                       onPresentationTimeout: onPresentationTimeout)
    }
}

/// Observes the pipeline, which publishes a new renderer for every stream it opens, and the
/// projection once it has read it.
@MainActor
private struct RendererSwitch: View {
    @ObservedObject var player: LeanStereoPlayer
    let kind: StereoContentKind
    let eyeAspectRatio: Double?
    let cornerRadius: CGFloat
    let isShownImmersive: Bool
    let caption: AnyView?
    let onPresentationTimeout: () -> Void

    var body: some View {
        if let renderer = player.videoRenderer, let projection, !isShownImmersive {
            StereoVideoSurface(player: player, renderer: renderer, projection: projection,
                               cornerRadius: cornerRadius, caption: caption,
                               onPresentationTimeout: onPresentationTimeout)
                .id(ObjectIdentifier(renderer))
        } else {
            Color.black
        }
    }

    private var projection: SurfaceProjection? {
        switch kind {
        case .frameCompatible:
            eyeAspectRatio.map { .flat(eyeAspectRatio: $0) }
        case .immersive:
            player.layout?.mesh.map { .mesh($0, packing: player.layout?.packing) }
        }
    }
}

@MainActor
private final class PipelineBackend: StereoPlaybackBackend {
    let player: LeanStereoPlayer

    init(player: LeanStereoPlayer) { self.player = player }

    /// What googlevideo.com expects from the VISIONOS client's streams.
    private static let headers = [
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) "
            + "Version/26.0 Safari/605.1.15",
        "Origin": "https://www.youtube.com",
        "Referer": "https://www.youtube.com/"
    ]

    func open(_ plan: StereoPlaybackPlan, startAt: Double, shouldPlay: Bool) async throws -> Bool {
        try await player.open(plan: plan, headers: Self.headers, startAt: startAt, shouldPlay: shouldPlay)
    }
    func play() { player.play() }
    func pause() { player.pause() }
    func seek(to seconds: Double) { player.seek(to: seconds) }
    func stop() { player.stop() }
}
#endif
