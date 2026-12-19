import Foundation
import Observation

/// The engine a session drives; `open` returns whether playback may start right away.
@MainActor
public protocol StereoPlaybackBackend: AnyObject {
    func open(_ plan: StereoPlaybackPlan, startAt: Double, shouldPlay: Bool) async throws -> Bool
    func play()
    func pause()
    func seek(to seconds: Double)
    func stop()
}

/// Loads a video's stereo streams and plays the best one, falling back to the next codec at the
/// same position when loading, decoding or seeking fails.
@MainActor @Observable
public final class StereoPlaybackSession {
    public enum Phase: Sendable, Equatable { case idle, loading, playing, paused, ended, failed }
    public private(set) var phase: Phase = .idle
    public private(set) var plan: StereoPlaybackPlan?
    public private(set) var attempts: [String] = []
    public private(set) var error: String?
    /// The loaded video's qualities within the device's limits, highest first (see `qualities`).
    public private(set) var qualities: [(height: Int, fps: Int)] = []
    private let backend: any StereoPlaybackBackend
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    private var generation = 0
    private var candidates: [StereoPlaybackPlan] = []
    private var nextCandidate = 0
    /// What the caller last asked for; while loading it decides whether the loaded stream plays.
    private var wantsPlayback = false

    public init(backend: any StereoPlaybackBackend) {
        self.backend = backend
    }

    /// - Parameters:
    ///   - startAt: where playback begins, in seconds.
    ///   - shouldPlay: whether it plays once loaded; `play()` and `pause()` while loading change it.
    @discardableResult
    public func start(videoID: String, codec: StereoCodec? = nil, kind: StereoContentKind = .frameCompatible,
                      budget: StereoDecodeBudget = .unlimited, startAt: Double = 0, shouldPlay: Bool = true,
                      response: @escaping @Sendable () async throws -> Data) -> Task<Void, Never> {
        stop()
        let token = generation
        wantsPlayback = shouldPlay
        let position = startAt.isFinite ? max(0, startAt) : 0
        phase = .loading
        attempts = []
        error = nil
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await response()
                guard self.isCurrent(token) else { return }
                let catalog = try await Task.detached { try StereoStreamCatalog.parse(data, expectedVideoID: videoID) }.value
                guard self.isCurrent(token) else { return }
                self.qualities = catalog.qualities(for: kind, codec: codec, budget: budget)
                self.candidates = try catalog.plans(for: kind, codec: codec, budget: budget)
                await self.tryRemainingCandidates(at: position, token: token)
            } catch {
                guard self.isCurrent(token) else { return }
                // a failed fetch says so, rather than passing for a video without playable 3D
                self.failTerminal(error is StereoProbeError ? String(reflecting: error) : "\(error)")
            }
        }
        loadTask = task
        return task
    }

    /// A later range/decoder/seek failure continues with the remaining codec, not AV1 again.
    @discardableResult
    public func reportPlaybackFailure(_ message: String, at position: Double = 0) -> Task<Void, Never>? {
        guard phase != .idle, phase != .failed else { return nil }
        if let plan { attempts.append("\(plan.codec.rawValue): \(message)") }
        guard nextCandidate < candidates.count else {
            failTerminal(message)
            return nil
        }
        if phase != .loading { wantsPlayback = phase == .playing }
        generation += 1
        let token = generation
        loadTask?.cancel()
        backend.stop()
        plan = nil
        phase = .loading
        error = nil
        let target = position.isFinite ? max(0, position) : 0
        let task = Task { [weak self] in
            guard let self else { return }
            await self.tryRemainingCandidates(at: target, token: token)
        }
        loadTask = task
        return task
    }

    private func tryRemainingCandidates(at position: Double, token: Int) async {
        while nextCandidate < candidates.count {
            guard isCurrent(token) else { return }
            let candidate = candidates[nextCandidate]
            nextCandidate += 1
            do {
                plan = candidate
                let target = min(position, max(0, candidate.duration - 0.1))
                let openedPlaying = wantsPlayback
                let playbackPermitted = try await backend.open(candidate, startAt: target, shouldPlay: openedPlaying)
                guard isCurrent(token) else { return }
                // a play asked for during the load was never put to the backend, so it can't have refused it
                if wantsPlayback && (playbackPermitted || !openedPlaying) { backend.play(); phase = .playing }
                else { backend.pause(); phase = .paused }
                return
            } catch {
                guard isCurrent(token) else { return }
                backend.stop()
                attempts.append("\(candidate.codec.rawValue) \(candidate.video.width)x\(candidate.video.height): \(error)")
            }
        }
        guard isCurrent(token) else { return }
        failTerminal(String(reflecting: StereoProbeError.noPlayableStereo))
    }

    private func isCurrent(_ token: Int) -> Bool { token == generation && !Task.isCancelled }

    private func failTerminal(_ message: String) {
        stop()
        error = message
        phase = .failed
    }

    public func reportPlaybackEnded() {
        guard phase == .playing || phase == .paused else { return }
        backend.pause()
        phase = .ended
    }

    public func play() {
        wantsPlayback = true
        guard phase == .paused else { return }
        backend.play()
        phase = .playing
    }

    public func pause() {
        wantsPlayback = false
        guard phase == .playing else { return }
        backend.pause()
        phase = .paused
    }

    public func togglePlayback() {
        switch phase {
        case .playing: pause()
        case .paused: play()
        default: break
        }
    }

    /// From the end, too: the stream is still loaded, and seeking back leaves it paused there.
    public func seek(to seconds: Double) {
        guard phase == .playing || phase == .paused || phase == .ended, seconds.isFinite, let plan else { return }
        backend.seek(to: min(max(0, seconds), max(0, plan.duration - 0.1)))
        if phase == .ended { phase = .paused }
    }

    public func stop() {
        generation += 1
        loadTask?.cancel()
        loadTask = nil
        backend.stop()
        candidates = []
        nextCandidate = 0
        plan = nil
        phase = .idle
    }
}
