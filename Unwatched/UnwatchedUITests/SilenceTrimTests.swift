//
//  SilenceTrimTests.swift
//  Unwatched
//

import AVFoundation
import XCTest
import UnwatchedShared

final class SilenceTrimTests: XCTestCase {

    private struct Pause {
        let start: Double
        let length: Double
        var end: Double { start + length }
    }

    /// One generated episode: how loud its speech is, and what sits under its pauses.
    private struct Mix {
        let name: String
        let speechLevel: Float
        /// Room tone under the pauses, relative to speech; nil for digital silence.
        let roomToneDb: Float?
    }

    private static let pauses = [
        Pause(start: 2.0, length: 1.0),
        Pause(start: 5.0, length: 0.6),
        Pause(start: 8.0, length: 3.0),
        Pause(start: 13.0, length: 0.45),
        Pause(start: 16.0, length: 2.0),
        Pause(start: 20.0, length: 0.4)
    ]
    private static let episodeLength: Double = 24

    private struct Piece {
        let start: Double
        let length: Double
        var end: Double { start + length }
    }

    // MARK: - Tests

    func testNothingOutsideAPauseIsEverDropped() throws {
        for mix in Self.mixes {
            let pieces = try trim(mix)
            var previousEnd = 0.0
            for piece in pieces {
                if piece.start - previousEnd > 0.001 {
                    let real = Self.pauses.contains {
                        previousEnd >= $0.start - Self.edge && piece.start <= $0.end + Self.edge
                    }
                    XCTAssertTrue(real, "\(mix.name): dropped \(previousEnd)–\(piece.start)")
                }
                previousEnd = piece.end
            }
        }
    }

    func testPlaybackCoversTheFileFromStartToEnd() throws {
        for mix in Self.mixes {
            let pieces = try trim(mix)
            XCTAssertEqual(pieces.first?.start ?? -1, 0, accuracy: 0.001, mix.name)
            XCTAssertEqual(pieces.last?.end ?? -1, Self.episodeLength, accuracy: 0.05, mix.name)
        }
    }

    func testSavingMatchesWhatTheArithmeticPromises() throws {
        for mix in Self.mixes {
            let played = try trim(mix).reduce(0) { $0 + $1.length }
            let promised = Self.pauses.reduce(0.0) { total, pause in
                let frames = Int(pause.length * Self.sampleRate)
                return total + Double(frames - SilenceRemover.playedFrames(ofPause: frames)) / Self.sampleRate
            }
            XCTAssertEqual(Self.episodeLength - played, promised, accuracy: 0.35, mix.name)
        }
    }

    func testEveryPauseIsShortenedToALittleOfItself() throws {
        let played = try trim(Self.mixes[1]).reduce(0) { $0 + $1.length }
        let pauseTime = Self.pauses.reduce(0) { $0 + $1.length }
        XCTAssertTrue(
            Self.pauses.allSatisfy {
                let frames = Int($0.length * Self.sampleRate)
                return SilenceRemover.playedFrames(ofPause: frames) < frames
            },
            "a pause was left untouched"
        )
        XCTAssertLessThan(
            Self.episodeLength - played, pauseTime, "more than the pauses was dropped"
        )
        XCTAssertGreaterThan(
            Self.episodeLength - played, pauseTime * 0.6, "less than six tenths of the quiet was trimmed"
        )
    }

    func testSpeechComesOutUnattenuated() throws {
        for mix in Self.mixes {
            let peak = try trim(mix, peak: true).1
            XCTAssertGreaterThan(peak, mix.speechLevel * 0.9, mix.name)
        }
    }

    func testAResetStartsOverAtTheNewPosition() throws {
        let url = try Self.makeEpisode(Self.mixes[1])
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let remover = SilenceRemover(format: format)

        _ = try Self.feed(file, into: remover, seconds: 4)
        let frame = AVAudioFramePosition(12 * format.sampleRate)
        file.framePosition = frame
        remover.reset(startingAt: frame)
        let after = try Self.feed(file, into: remover, seconds: 4)

        XCTAssertEqual(after.first?.start ?? -1, 12, accuracy: 0.001, "the first piece is not where the seek went")
        XCTAssertTrue(after.allSatisfy { $0.start >= 12 }, "a piece from before the seek was still held")
    }

    func testTheEngineReportsTheEpisodesOwnClock() throws {
        let engine = try loadedEngine(startAt: 5)
        XCTAssertEqual(engine.duration, Self.episodeLength, accuracy: 0.05, "the file's length, not the played one")
        XCTAssertEqual(engine.currentTime, 5, accuracy: 0.05, "loaded away from where it was asked to start")
        XCTAssertEqual(engine.playedTime, 0, accuracy: 0.001, "nothing has been rendered yet")

        engine.seek(to: 15)
        XCTAssertEqual(engine.currentTime, 15, accuracy: 0.05)
    }

    func testASeekLandsInTheNextGapBetweenWords() throws {
        let url = try Self.makeEpisode(Self.mixes[1])
        defer { try? FileManager.default.removeItem(at: url) }
        // speech up to the pauses at 2 and 5 s
        XCTAssertEqual(try Self.gapOffset(in: url, at: 1.85), 0.15, accuracy: Self.edge)
        XCTAssertEqual(try Self.gapOffset(in: url, at: 4.9), 0.1, accuracy: Self.edge)
        XCTAssertEqual(try Self.gapOffset(in: url, at: 2.3), 0, accuracy: 0.001, "already in a pause")

        let engine = try loadedEngine()
        engine.seek(to: 1.85, betweenWords: true)
        let settled = expectation(description: "the renderer caught up")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settled.fulfill() }
        wait(for: [settled], timeout: 5)
        XCTAssertEqual(engine.currentTime, 2, accuracy: Self.edge)
    }

    func testASeekStaysPutWithoutAGap() throws {
        let buffer = try Self.constantBuffer()
        XCTAssertEqual(SeekSplice.gapOffset(in: buffer), 0)
    }

    func testTheFadeInCarriesOnAcrossBuffers() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1))
        var done = 0
        var played: [Float] = []
        for _ in 0..<4 {
            let buffer = try Self.constantBuffer(format: format, frames: 200)
            done = SeekSplice.fadeIn(buffer, done: done)
            played += UnsafeBufferPointer(start: try XCTUnwrap(buffer.floatChannelData)[0], count: 200)
        }
        XCTAssertEqual(played[0], 0)
        XCTAssertEqual(played, played.sorted(), "the fade started over")
        XCTAssertEqual(played.last, 1)
    }

    func testTheVolumeIsBackAfterASeek() throws {
        let engine = try loadedEngine()
        engine.play(rate: 1)
        engine.seek(to: 10, betweenWords: true)
        XCTAssertEqual(engine.volume, 1)
        engine.volume = 0.5
        engine.seek(to: 15)
        XCTAssertEqual(engine.volume, 0.5, "a dip for a seek isn't the volume that was asked for")
    }

    /// `flush()` blocks for tens of milliseconds and every caller is on the main actor.
    func testSeekingDoesNotBlockTheCaller() throws {
        let engine = try loadedEngine()
        engine.play(rate: 1)
        var worst: Double = 0
        var last: Double = 0
        for step in 0..<40 {
            last = 4 + Double(step) * 0.4
            let started = Date()
            engine.seek(to: last)
            worst = max(worst, Date().timeIntervalSince(started))
            XCTAssertEqual(engine.currentTime, last, accuracy: 0.05, "the position lagged behind the seek")
        }
        XCTAssertLessThan(worst, 0.02, "a seek held its caller up for \(Int(worst * 1000))ms")

        // and the last of them is the one that plays: a scrub leaves the renderer where the finger stopped
        let playing = expectation(description: "playback carried on from the last seek")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { playing.fulfill() }
        wait(for: [playing], timeout: 5)
        XCTAssertGreaterThan(engine.currentTime, last, "playback never resumed after the scrub")
        XCTAssertLessThan(engine.currentTime, last + 3, "playback carried on from somewhere else entirely")
    }

    /// What the offline checks can't see: that the graph actually renders.
    func testTheEngineRendersAndTrimsWhatItPlays() throws {
        let engine = try loadedEngine()
        // four times over, so six seconds of episode takes a second and a half of test
        playUntilRendered(6, of: engine, at: 4)

        XCTAssertGreaterThan(engine.playedTime, 5, "the engine rendered nothing")
        XCTAssertTrue(engine.isPlaying)
        // the pauses at 2s and 5s are inside what has played, and are worth about a second between them
        XCTAssertGreaterThan(
            engine.currentTime, engine.playedTime + 0.5, "the episode's clock never pulled ahead of the audio"
        )
    }

    /// The renderer's clock runs on past the last sample enqueued.
    func testPlaybackEndsAtTheEndOfTheEpisode() throws {
        let engine = try loadedEngine(startAt: Self.episodeLength - 4)
        let ended = expectation(description: "the episode ended")
        engine.onEnded = { ended.fulfill() }
        engine.play(rate: 3)

        wait(for: [ended], timeout: 20)
        XCTAssertFalse(engine.isPlaying, "playback was left running past the end")
        // loading four seconds from the end and reading the file from the top instead played the whole episode
        // again, under a clock that said otherwise
        XCTAssertLessThan(engine.playedTime, 6, "the whole episode played, not the last few seconds of it")
        XCTAssertEqual(engine.currentTime, Self.episodeLength, accuracy: 1.5)
    }

    /// Fed per-channel buffers the renderer reports `.rendering` and puts out digital silence.
    func testTheRendererIsFedInterleavedAudio() throws {
        for channels in [1, 2] as [AVAudioChannelCount] {
            let decoded = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: channels))
            XCTAssertFalse(decoded.isInterleaved, "a decoded file is one buffer per channel")

            let fed = try XCTUnwrap(PodcastAudioEngine.rendererFormat(for: decoded))
            XCTAssertTrue(fed.isInterleaved, "\(channels) channel(s) would reach the renderer deinterleaved")
            XCTAssertEqual(fed.sampleRate, decoded.sampleRate)
            XCTAssertEqual(fed.channelCount, decoded.channelCount)
            XCTAssertEqual(fed.commonFormat, .pcmFormatFloat32)
        }
    }

    /// Both clocks count episode seconds, so at 3x they run three times as fast as the listener's
    /// own: what the saving costs a life is what they say divided by the rate.
    func testTheClocksRunAtThePlaybackRateNotTheWall() throws {
        let engine = try loadedEngine()
        let rate: Double = 3
        let wall = playUntilRendered(6, of: engine, at: rate)

        XCTAssertGreaterThan(engine.playedTime, 5.9, "the engine rendered nothing")
        XCTAssertEqual(engine.playedTime / wall, rate, accuracy: 0.5, "six seconds of audio took \(wall)s")
        XCTAssertEqual(engine.reading.rate, rate, accuracy: 0.001)
    }

    /// The epoch has to move before `seek` returns: the anchor is read on the next tick, which can
    /// come before the renderer's queue has got to the flush.
    func testTheTimelineEpochMovesWithTheSeekItself() throws {
        let engine = try loadedEngine()
        let epoch = engine.reading.epoch
        engine.seek(to: 15)
        XCTAssertNotEqual(engine.reading.epoch, epoch, "the two clocks parted company under one epoch")
        XCTAssertEqual(engine.currentTime, 15, accuracy: 0.05, "the episode's clock jumped, as it should")
    }

    // MARK: - Helpers

    private static func gapOffset(in url: URL, at seconds: Double) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        file.framePosition = AVAudioFramePosition(seconds * rate)
        let buffer = try XCTUnwrap(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(rate * 0.3))
        )
        try file.read(into: buffer)
        return Double(SeekSplice.gapOffset(in: buffer)) / rate
    }

    private static func constantBuffer(
        format: AVAudioFormat? = nil, frames: AVAudioFrameCount = 13_230
    ) throws -> AVAudioPCMBuffer {
        let standard = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        let format = try XCTUnwrap(format ?? standard)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let data = try XCTUnwrap(buffer.floatChannelData)
        for frame in 0..<Int(frames) { data[0][frame] = 1 }
        return buffer
    }

    private func loadedEngine(startAt: Double = 0) throws -> PodcastAudioEngine {
        let url = try Self.makeEpisode(Self.mixes[1])
        let engine = PodcastAudioEngine()
        addTeardownBlock {
            engine.unload()
            try? FileManager.default.removeItem(at: url)
        }
        let loaded = expectation(description: "loaded")
        Task.detached {
            try await engine.load(url: url, startAt: startAt)
            loaded.fulfill()
        }
        wait(for: [loaded], timeout: 5)
        return engine
    }

    /// Plays until that much audio has been rendered, and returns the wall time it took.
    @discardableResult
    private func playUntilRendered(
        _ seconds: Double, of engine: PodcastAudioEngine, at rate: Double
    ) -> Double {
        let started = Date()
        let deadline = started.addingTimeInterval(20)
        engine.play(rate: rate)
        while engine.playedTime < seconds, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        return Date().timeIntervalSince(started)
    }

    private static let sampleRate = 44_100.0

    /// How far outside a generated pause a detected edge may sit.
    private static let edge: Double = 0.06

    /// The last is mixed quietly, so its speech sits much nearer the threshold.
    private static let mixes = [
        Mix(name: "digital silence", speechLevel: 0.30, roomToneDb: nil),
        Mix(name: "room tone at -45 dB", speechLevel: 0.30, roomToneDb: -45),
        Mix(name: "room tone at -38 dB", speechLevel: 0.30, roomToneDb: -38),
        Mix(name: "a quietly mixed episode", speechLevel: 0.03, roomToneDb: -45)
    ]

    private func trim(_ mix: Mix) throws -> [Piece] {
        try trim(mix, peak: false).0
    }

    private func trim(_ mix: Mix, peak wantsPeak: Bool) throws -> ([Piece], Float) {
        let url = try Self.makeEpisode(mix)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try AVAudioFile(forReading: url)
        let remover = SilenceRemover(format: file.processingFormat)
        var peak: Float = 0
        let pieces = try Self.feed(file, into: remover, seconds: nil) { chunk in
            guard wantsPeak, let data = chunk.buffer.floatChannelData?[0] else { return }
            for index in 0..<Int(chunk.frameLength) { peak = Swift.max(peak, abs(data[index])) }
        }
        return (pieces, peak)
    }

    private static func feed(
        _ file: AVAudioFile,
        into remover: SilenceRemover,
        seconds: Double?,
        onChunk: (TrimmedChunk) -> Void = { _ in }
    ) throws -> [Piece] {
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate))
        else {
            return []
        }
        var pieces: [Piece] = []
        func take(_ chunks: [TrimmedChunk]) {
            for chunk in chunks {
                onChunk(chunk)
                pieces.append(Piece(
                    start: Double(chunk.fileStart) / format.sampleRate,
                    length: Double(chunk.frameLength) / format.sampleRate
                ))
            }
        }
        var read = 0.0
        while file.framePosition < file.length, seconds.map({ read < $0 }) ?? true {
            try file.read(into: buffer, frameCount: buffer.frameCapacity)
            guard buffer.frameLength > 0 else { break }
            read += Double(buffer.frameLength) / format.sampleRate
            take(remover.process(buffer))
        }
        if seconds == nil { take(remover.finish()) }
        return pieces
    }

    /// Speech wobbles rather than being a pure sine, so window levels differ.
    private static func makeEpisode(_ mix: Mix) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "silence-\(UUID().uuidString).wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let speechLevel = mix.speechLevel
        let roomTone = mix.roomToneDb.map { speechLevel * powf(10, $0 / 20) } ?? 0

        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let chunk = 0.05
        var time = 0.0
        var phase: Float = 0
        var seed: UInt64 = 12345
        while time < episodeLength {
            let frames = AVAudioFrameCount(sampleRate * chunk)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            buffer.frameLength = frames
            let data = try XCTUnwrap(buffer.floatChannelData?[0])
            let quiet = pauses.contains { time >= $0.start && time < $0.end }
            for index in 0..<Int(frames) {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let noise = Float(Int64(bitPattern: seed >> 11)) / Float(1 << 52) - 1
                if quiet {
                    data[index] = roomTone * noise
                } else {
                    phase += Float(2.0 * .pi * (180 + 60 * sin(time * 3)) / sampleRate)
                    data[index] = speechLevel * (sinf(phase) * 0.8 + noise * 0.2)
                }
            }
            try file.write(from: buffer)
            time += chunk
        }
        return url
    }
}
