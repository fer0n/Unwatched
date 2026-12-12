import Foundation
import Testing
@testable import UnwatchedStereoCore

struct StereoStreamCatalogTests {
    private func fixture() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "visionos-stereo", withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func recognizesStereoFromTheVisionOSResponse() throws {
        let catalog = try StereoStreamCatalog.parse(fixture(), expectedVideoID: "3HTk3t3tyAo")
        #expect(catalog.title == "the magic of face computers...")
        #expect(catalog.formats.first?.packing == .topBottom)
        #expect(catalog.formats.first?.projection == "RECTANGULAR")
        #expect(catalog.formats.first?.width == 3840)
        #expect(catalog.formats.first?.height == 4320)
    }

    @Test(arguments: ["STEREO_LAYOUT_UNKNOWN", "STEREO_LAYOUT_MONO"])
    func unknownPackingIsNotStereo(value: String) throws {
        let text = String(decoding: try fixture(), as: UTF8.self).replacingOccurrences(of: "STEREO_LAYOUT_TOP_BOTTOM", with: value)
        let catalog = try StereoStreamCatalog.parse(Data(text.utf8), expectedVideoID: "3HTk3t3tyAo")
        #expect(!catalog.formats.isEmpty)
        #expect(catalog.formats.allSatisfy { $0.packing == nil })
    }

    @Test func absentStereoHintsDoNotUseTheVideoIDAsAWhitelist() throws {
        let data = Data(#"{"playabilityStatus":{"status":"OK"},"videoDetails":{"videoId":"3HTk3t3tyAo"},"streamingData":{"formats":[{"itag":18,"mimeType":"video/mp4","width":640,"height":360,"projectionType":"RECTANGULAR"}]}}"#.utf8)
        let catalog = try StereoStreamCatalog.parse(data, expectedVideoID: "3HTk3t3tyAo")
        #expect(catalog.formats.count == 1)
        #expect(catalog.formats.first?.packing == nil)
    }

    @Test func rejectsAResponseForAnotherVideo() throws {
        #expect(throws: (any Error).self) {
            try StereoStreamCatalog.parse(fixture(), expectedVideoID: "another-video")
        }
    }

    @Test func rejectsUnavailableVideo() throws {
        let text = String(decoding: try fixture(), as: UTF8.self).replacingOccurrences(of: #""OK""#, with: #""LOGIN_REQUIRED""#)
        #expect(throws: (any Error).self) {
            try StereoStreamCatalog.parse(Data(text.utf8), expectedVideoID: "3HTk3t3tyAo")
        }
    }
}
