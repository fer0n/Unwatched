import Foundation
import Testing
import UnwatchedSpatial

struct SpatialAvailabilityTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func frameCompatible3DIsStereo() throws {
        #expect(try SpatialAvailability(response: fixture("visionos-stereo"), videoID: "3HTk3t3tyAo") == .stereo)
    }

    /// Until the portal lands, VR180 plays flat.
    @Test func vr180IsNotStereoYet() throws {
        #expect(try SpatialAvailability(response: fixture("visionos-vr180"), videoID: "4SuahQ5YRhg") == .none)
    }

    @Test func aResponseForAnotherVideoIsRejected() throws {
        #expect(throws: (any Error).self) {
            try SpatialAvailability(response: fixture("visionos-stereo"), videoID: "dQw4w9WgXcQ")
        }
    }
}
