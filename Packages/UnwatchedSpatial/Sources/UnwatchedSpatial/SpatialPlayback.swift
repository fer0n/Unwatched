#if os(visionOS)
import Foundation
import SwiftUI
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// One 3D video's playback: the best stream this device decodes in real time, and the next codec
/// at the same position when one fails. The app drives it like any other engine.
@MainActor
public final class SpatialPlayback {
    public let player = LeanStereoPlayer()
    public let session: StereoPlaybackSession

    public init() {
        session = StereoPlaybackSession(backend: PipelineBackend(player: player))
    }

    /// - Parameter response: the raw VISIONOS player response; its stream URLs expire after hours.
    public func start(videoID: String, startAt: Double, shouldPlay: Bool,
                      response: @escaping @Sendable () async throws -> Data) {
        session.start(videoID: videoID, budget: .leanPipeline, startAt: startAt, shouldPlay: shouldPlay,
                      response: response)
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

    public var phase: StereoPlaybackSession.Phase { session.phase }

    /// Width over height of one eye's picture, once a stream is chosen.
    public var eyeAspectRatio: Double? { session.plan?.aspectRatio }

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

/// The video of a `SpatialPlayback`: black until a stream is open, then the stereo surface.
@MainActor
public struct SpatialPlaybackSurface: View {
    private let playback: SpatialPlayback
    private let cornerRadius: CGFloat
    private let onPresentationTimeout: () -> Void

    /// - Parameters:
    ///   - cornerRadius: in points.
    ///   - onPresentationTimeout: stereo never showed up; see `StereoVideoSurface`.
    public init(playback: SpatialPlayback, cornerRadius: CGFloat = 0, onPresentationTimeout: @escaping () -> Void) {
        self.playback = playback
        self.cornerRadius = cornerRadius
        self.onPresentationTimeout = onPresentationTimeout
    }

    public var body: some View {
        RendererSwitch(player: playback.player, eyeAspectRatio: playback.eyeAspectRatio,
                       cornerRadius: cornerRadius, onPresentationTimeout: onPresentationTimeout)
    }
}

/// Observes the pipeline, which publishes a new renderer for every stream it opens.
@MainActor
private struct RendererSwitch: View {
    @ObservedObject var player: LeanStereoPlayer
    let eyeAspectRatio: Double?
    let cornerRadius: CGFloat
    let onPresentationTimeout: () -> Void

    var body: some View {
        if let renderer = player.videoRenderer, let eyeAspectRatio {
            StereoVideoSurface(player: player, renderer: renderer, eyeAspectRatio: eyeAspectRatio,
                               cornerRadius: cornerRadius, onPresentationTimeout: onPresentationTimeout)
                .id(ObjectIdentifier(renderer))
        } else {
            Color.black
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
