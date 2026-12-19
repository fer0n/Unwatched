import Foundation
import Testing
@testable import UnwatchedStereoCore

struct StereoPlaybackPlanTests {
    private func catalog(replacing old: String = "unused", with new: String = "unused") throws -> StereoStreamCatalog {
        let url = try #require(Bundle.module.url(forResource: "visionos-stereo", withExtension: "json", subdirectory: "Fixtures"))
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self).replacingOccurrences(of: old, with: new)
        return try StereoStreamCatalog.parse(Data(text.utf8), expectedVideoID: "3HTk3t3tyAo")
    }

    @Test func prefersAV1AndKeepsVP9AsTheFallback() throws {
        let plans = try catalog().playbackPlans()
        #expect(plans.map(\.codec) == [.av1, .vp9])
        let first = try #require(plans.first)
        #expect(first.eyeWidth == 3840)
        #expect(first.eyeHeight == 2160)
        #expect(first.aspectRatio == 16.0 / 9.0)
        #expect(first.audio.itag == 140)
        #expect(first.video.url?.path == "/videoplayback")
        #expect(first.audio.url?.query?.contains("lang=original") == true)
        #expect(first.duration == 1072)
    }

    @Test func attemptsOnlyTheBestStreamOfEachCodec() throws {
        let url = try #require(Bundle.module.url(forResource: "visionos-stereo", withExtension: "json", subdirectory: "Fixtures"))
        var response = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var streaming = try #require(response["streamingData"] as? [String: Any])
        var formats = try #require(streaming["adaptiveFormats"] as? [[String: Any]])
        var lower = formats[0]
        lower["itag"] = 401
        lower["width"] = 1920
        lower["height"] = 2160
        formats.append(lower)
        streaming["adaptiveFormats"] = formats
        response["streamingData"] = streaming
        let catalog = try StereoStreamCatalog.parse(JSONSerialization.data(withJSONObject: response), expectedVideoID: "3HTk3t3tyAo")
        let plans = try catalog.playbackPlans()
        #expect(plans.map(\.video.itag) == [571, 313])
    }

    @Test func inaccessibleAV1DoesNotPreventTheVP9Attempt() throws {
        let plans = try catalog(replacing: "https://r1.googlevideo.com/videoplayback?itag=571&test=1", with: "file:///tmp/not-media").playbackPlans()
        #expect(plans.map(\.codec) == [.vp9])
    }

    @Test func missingStereoMetadataDoesNotBorrowItFromAnotherStream() throws {
        #expect(throws: StereoProbeError.noStereo) {
            try catalog(replacing: "STEREO_LAYOUT_TOP_BOTTOM", with: "UNKNOWN").playbackPlans()
        }
    }

    @Test func nonRectangularProjectionIsNotStretchedOntoTheScreen() throws {
        #expect(throws: StereoProbeError.noPlayableStereo) {
            try catalog(replacing: "RECTANGULAR", with: "MESH").playbackPlans()
        }
    }

    @Test func oddPackedDimensionsAreRejected() throws {
        let plans = try catalog(replacing: #""height": 4320"#, with: #""height": 4319"#).playbackPlans()
        #expect(plans.map(\.codec) == [.vp9])
    }

    @Test func aSuccessfulPlanAlwaysHasAudio() throws {
        #expect(throws: StereoProbeError.missingAudio) {
            try catalog(replacing: "https://r1.googlevideo.com/videoplayback?itag=140&lang=original", with: "https://googlevideo.com.evil.example/audio").playbackPlans()
        }
    }

    @Test func automaticSelectionNeverPicksH264() throws {
        let plans = try catalog().playbackPlans(codec: nil)
        #expect(!plans.map(\.codec).contains(.h264))
    }

    @Test(arguments: [(StereoCodec.av1, 571), (.vp9, 313), (.h264, 137)])
    func aPickedCodecYieldsOnlyThatCodec(codec: StereoCodec, itag: Int) throws {
        let plans = try catalog().playbackPlans(codec: codec)
        #expect(plans.map(\.video.itag) == [itag])
        #expect(plans.first?.audio.itag == 140)
    }

    @Test func pickedH264KeepsItsPackedDimensions() throws {
        let plan = try #require(try catalog().playbackPlans(codec: .h264).first)
        #expect(plan.eyeWidth == 960)
        #expect(plan.eyeHeight == 540)
    }

    @Test func aPickedCodecWithoutAStreamSaysSo() throws {
        #expect(throws: StereoProbeError.codecUnavailable(.h264)) {
            try catalog(replacing: "avc1.640020", with: "hev1.1.6.L93.B0").playbackPlans(codec: .h264)
        }
    }

    @Test func aPickedCodecDoesNotHideMissingStereo() throws {
        #expect(throws: StereoProbeError.noPlayableStereo) {
            try catalog(replacing: "RECTANGULAR", with: "MESH").playbackPlans(codec: .vp9)
        }
    }

    @Test func correctlySplitsSideBySideDimensions() throws {
        let plans = try catalog(replacing: "STEREO_LAYOUT_TOP_BOTTOM", with: "STEREO_LAYOUT_LEFT_RIGHT").playbackPlans()
        let plan = try #require(plans.first)
        #expect(plan.eyeWidth == 1920)
        #expect(plan.eyeHeight == 4320)
    }
}
