import Foundation
import Testing
@testable import UnwatchedStereoCore

@MainActor
struct StereoPlaybackSessionTests {
    private func data() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "visionos-stereo", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func startsAV1AndForwardsControls() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        #expect(session.phase == .playing)
        #expect(session.plan?.codec == .av1)
        #expect(backend.loaded == [.av1])
        session.togglePlayback()
        #expect(session.phase == .paused)
        #expect(backend.pauses == 1)
        session.togglePlayback()
        #expect(session.phase == .playing)
        #expect(backend.plays == 2)
        session.seek(to: 50)
        #expect(backend.seeks == [50])
        session.stop()
        #expect(session.phase == .idle)
        #expect(session.plan == nil)
        #expect(backend.stops >= 1)
    }

    @Test func failedAV1UsesVP9AndReportsTheAttempt() async throws {
        let backend = FakeBackend()
        backend.failAV1 = true
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        #expect(backend.loaded == [.av1, .vp9])
        #expect(session.plan?.codec == .vp9)
        #expect(!session.attempts.isEmpty)
        #expect(session.phase == .playing)
    }

    @Test func pickedVP9SkipsAV1() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", codec: .vp9, response: { data }).value
        #expect(backend.loaded == [.vp9])
        #expect(session.plan?.codec == .vp9)
        #expect(session.phase == .playing)
    }

    @Test func pickedH264IsLoadedOnRequest() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", codec: .h264, response: { data }).value
        #expect(backend.loaded == [.h264])
        #expect(session.phase == .playing)
    }

    @Test func aFailedPickedCodecDoesNotFallBackToAnother() async throws {
        let backend = FakeBackend()
        backend.failAV1 = true
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", codec: .av1, response: { data }).value
        #expect(backend.loaded == [.av1])
        #expect(session.phase == .failed)
        #expect(session.attempts.count == 1)
    }

    @Test func closingDuringLoadCannotRestartPlayback() async throws {
        let backend = FakeBackend()
        backend.blocks = true
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        let task = session.start(videoID: "3HTk3t3tyAo", response: { data })
        await backend.waitUntilOpening()
        session.stop()
        backend.resumeOpen()
        await task.value
        #expect(session.phase == .idle)
        #expect(session.plan == nil)
        #expect(backend.plays == 0)
    }

    @Test func exhaustedCandidatesFailWithoutStartingMono() async throws {
        let backend = FakeBackend()
        backend.failAll = true
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        #expect(session.phase == .failed)
        #expect(session.error != nil)
        #expect(session.plan == nil)
        #expect(backend.plays == 0)
        #expect(backend.loaded == [.av1, .vp9])
    }

    @Test func aRendererFailureStopsTransportAndCannotRemainPlaying() async throws {
        let backend = FakeBackend()
        backend.failAV1 = true // Terminal only after the available VP9 fallback is also exhausted.
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        let stops = backend.stops
        session.reportPlaybackFailure("Native renderer failed (42)")
        #expect(session.phase == .failed)
        #expect(session.error == "Native renderer failed (42)")
        #expect(session.plan == nil)
        #expect(backend.stops > stops)
        session.togglePlayback()
        #expect(backend.plays == 1)
    }

    @Test func recoversFromAnAV1PlaybackOrSeekFailureAtTheCurrentPosition() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        await session.reportPlaybackFailure("AV1 range request failed", at: 80)?.value
        #expect(backend.loaded == [.av1, .vp9])
        #expect(backend.starts == [0, 80])
        #expect(session.plan?.codec == .vp9)
        #expect(session.phase == .playing)
        #expect(session.attempts.last?.contains("AV1 range request failed") == true)
    }

    @Test func preservesPauseWhenRecoveringAfterASeekFailure() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        session.togglePlayback()
        await session.reportPlaybackFailure("AV1 seek failed", at: 42)?.value
        #expect(backend.loaded == [.av1, .vp9])
        #expect(backend.starts == [0, 42])
        #expect(session.phase == .paused)
        #expect(backend.plays == 1)
    }

    @Test func closingDuringRuntimeFallbackCannotRestartTheTest() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        backend.blocks = true
        let recovery = try #require(session.reportPlaybackFailure("AV1 failed", at: 50))
        await backend.waitUntilOpening()
        session.stop()
        backend.resumeOpen()
        await recovery.value
        #expect(session.phase == .idle)
        #expect(session.plan == nil)
        #expect(backend.plays == 1)
    }

    @Test func atTheEndOnlyASeekBringsItBack() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        session.reportPlaybackEnded()
        #expect(session.phase == .ended)
        session.togglePlayback()
        session.play()
        #expect(backend.plays == 1)
        #expect(session.phase == .ended)
        session.seek(to: 20)
        #expect(backend.seeks == [20])
        #expect(session.phase == .paused)
    }

    @Test func aDeniedStartupResumeRemainsPausedWithoutConsumingVP9() async throws {
        let backend = FakeBackend()
        backend.playbackPermitted = false
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        #expect(session.phase == .paused)
        #expect(backend.loaded == [.av1])
        #expect(backend.plays == 0)
    }

    @Test func startsPausedAtTheRequestedPosition() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", startAt: 42, shouldPlay: false, response: { data }).value
        #expect(backend.starts == [42])
        #expect(session.phase == .paused)
        #expect(backend.plays == 0)
    }

    @Test func aPlayDuringTheLoadStartsTheLoadedStream() async throws {
        let backend = FakeBackend()
        backend.blocks = true
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        let task = session.start(videoID: "3HTk3t3tyAo", shouldPlay: false, response: { data })
        await backend.waitUntilOpening()
        session.play()
        #expect(session.phase == .loading)
        backend.resumeOpen()
        await task.value
        #expect(session.phase == .playing)
        #expect(backend.plays == 1)
    }

    @Test func playAndPauseAreIdempotent() async throws {
        let backend = FakeBackend()
        let session = StereoPlaybackSession(backend: backend)
        let data = try data()
        await session.start(videoID: "3HTk3t3tyAo", response: { data }).value
        let plays = backend.plays
        session.play()
        #expect(backend.plays == plays)
        session.pause()
        session.pause()
        #expect(backend.pauses == 1)
        #expect(session.phase == .paused)
    }

    private final class FakeBackend: StereoPlaybackBackend {
        enum Failure: Error { case inaccessible }
        var failAV1 = false
        var playbackPermitted = true
        var failAll = false
        var blocks = false
        var loaded: [StereoCodec] = []
        var starts: [Double] = []
        var plays = 0
        var pauses = 0
        var stops = 0
        var seeks: [Double] = []
        private var openContinuation: CheckedContinuation<Void, Never>?
        private var waitingForOpen: CheckedContinuation<Void, Never>?

        func open(_ plan: StereoPlaybackPlan, startAt: Double, shouldPlay: Bool) async throws -> Bool {
            loaded.append(plan.codec)
            starts.append(startAt)
            if blocks {
                await withCheckedContinuation { continuation in
                    openContinuation = continuation
                    waitingForOpen?.resume()
                    waitingForOpen = nil
                }
            }
            if failAll || (failAV1 && plan.codec == .av1) { throw Failure.inaccessible }
            return shouldPlay && playbackPermitted
        }
        func waitUntilOpening() async {
            if openContinuation != nil { return }
            await withCheckedContinuation { waitingForOpen = $0 }
        }
        func resumeOpen() { openContinuation?.resume(); openContinuation = nil }
        func play() { plays += 1 }
        func pause() { pauses += 1 }
        func seek(to seconds: Double) { seeks.append(seconds) }
        func stop() { stops += 1 }
    }
}
