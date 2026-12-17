import Foundation
import Testing
@testable import UnwatchedStereoCore

struct ImmersivePlanTests {
    private func catalog(_ name: String, _ videoID: String) throws -> StereoStreamCatalog {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try StereoStreamCatalog.parse(Data(contentsOf: url), expectedVideoID: videoID)
    }

    @Test func vr180IsAMeshWithoutAStereoLayoutAndTakesItsMeshFromTheSmallestWebM() throws {
        let catalog = try catalog("visionos-vr180", "4SuahQ5YRhg")
        #expect(throws: StereoProbeError.noStereo) { try catalog.playbackPlans() }
        let plans = try catalog.immersivePlans()
        #expect(plans.map(\.codec) == [.av1, .vp9])
        let first = try #require(plans.first)
        #expect(first.projection == .mesh)
        #expect(first.packing == nil)
        #expect(first.video.width == 7680)
        let source = try #require(first.projectionSource)
        #expect(source.mimeType.hasPrefix("video/webm"))
        let webMSizes = catalog.formats.filter { $0.mimeType.hasPrefix("video/webm") }.map { $0.width * $0.height }
        #expect(source.width * source.height == webMSizes.min())
    }

    @Test func equirectangularTopBottomNeedsNoMeshSource() throws {
        let plans = try catalog("visionos-equi360-3d", "G6-hgdatqFc").immersivePlans()
        let first = try #require(plans.first)
        #expect(first.projection == .equirectangular)
        #expect(first.packing == .topBottom)
        #expect(first.projectionSource == nil)
        #expect(first.eyeHeight == first.video.height / 2)
    }

    @Test func aPickedCodecLimitsTheImmersivePlans() throws {
        let catalog = try catalog("visionos-eac360", "sPyAQQklc1s")
        #expect(try catalog.immersivePlans(codec: .vp9).map(\.codec) == [.vp9])
        #expect(try catalog.plans(for: .immersive, codec: .h264).map(\.codec) == [.h264])
    }

    @Test func frameCompatibleStereoIsNotImmersive() throws {
        let catalog = try catalog("visionos-stereo", "3HTk3t3tyAo")
        #expect(throws: StereoProbeError.noStereo) { try catalog.immersivePlans() }
    }
}

struct DecodeBudgetTests {
    private func catalog(_ name: String, _ videoID: String) throws -> StereoStreamCatalog {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try StereoStreamCatalog.parse(Data(contentsOf: url), expectedVideoID: videoID)
    }

    private let m2 = StereoDecodeBudget(maxPixelRate: [.av1: StereoDecodeBudget.softwareAV1PixelRate],
                                        preference: [.vp9, .av1])

    @Test func softwareAV1SkipsVR180At8K60AndHardwareVP9WinsTheTie() throws {
        let plans = try catalog("visionos-vr180", "4SuahQ5YRhg").immersivePlans(budget: m2)
        #expect(plans.map(\.codec) == [.vp9, .av1])
        #expect(plans.allSatisfy { $0.video.width == 3840 && $0.video.height == 2160 })
    }

    @Test func withoutABudgetVR180StartsWithAV1At8K() throws {
        let first = try #require(try catalog("visionos-vr180", "4SuahQ5YRhg").immersivePlans().first)
        #expect(first.codec == .av1)
        #expect(first.video.width == 7680)
    }

    @Test func theMeasured3DStreamStaysWithinTheSoftwareBudget() throws {
        let first = try #require(try catalog("visionos-stereo", "3HTk3t3tyAo").playbackPlans(budget: m2).first)
        #expect(first.codec == .av1)
        #expect(first.video.height == 4320)
    }

    @Test func aPickedCodecAlsoRespectsTheBudget() throws {
        let plans = try catalog("visionos-vr180", "4SuahQ5YRhg").immersivePlans(codec: .av1, budget: m2)
        #expect(plans.map(\.video.height) == [2160])
    }

    @Test func eightKAt30ExceedsTheSoftwareBudget() throws {
        let first = try #require(try catalog("visionos-equi360-3d", "G6-hgdatqFc").immersivePlans(budget: m2).first)
        #expect(first.video.width * first.video.height <= 3840 * 2160)
    }

    @Test func aQualityCapOf1080pPlaysTheStereoVideoInHardwareVP9() throws {
        let plans = try catalog("visionos-stereo", "3HTk3t3tyAo").playbackPlans(budget: m2.capped(at: 1080))
        let first = try #require(plans.first)
        #expect(first.codec == .vp9)
        #expect(first.video.qualityHeight == 1080)
    }

    @Test func aCapAt2160pStillAllowsTheStereoVideosAV1() throws {
        let first = try #require(try catalog("visionos-stereo", "3HTk3t3tyAo").playbackPlans(budget: m2.capped(at: 2160)).first)
        #expect(first.codec == .av1)
    }

    @Test func aCapAppliesWithinEachCodec() throws {
        let plans = try catalog("visionos-vr180", "4SuahQ5YRhg").immersivePlans(budget: m2.capped(at: 1440))
        #expect(plans.map(\.codec) == [.vp9, .av1])
        #expect(plans.allSatisfy { $0.video.height == 1440 })
    }

    @Test func aCapBelowEveryStreamPlaysTheSmallest() throws {
        // H.264 (540p per eye) is never picked automatically, so the smallest is VP9's
        let plans = try catalog("visionos-stereo", "3HTk3t3tyAo").playbackPlans(budget: m2.capped(at: 360))
        #expect(plans.map(\.codec) == [.vp9])
        #expect(plans.map(\.video.qualityHeight) == [1080])
    }

    @Test func qualitiesListWhatACapCanPickPerEye() throws {
        let qualities = try catalog("visionos-stereo", "3HTk3t3tyAo").qualities(for: .frameCompatible, budget: m2)
        #expect(qualities.map(\.height) == [2160, 1080])
    }

    @Test func qualitiesLeaveOutWhatTheDeviceCannotDecode() throws {
        let catalog = try catalog("visionos-vr180", "4SuahQ5YRhg")
        #expect(catalog.qualities(for: .immersive).first?.height == 4096)
        let onM2 = catalog.qualities(for: .immersive, budget: m2.capped(at: 720))
        #expect(onM2.first?.height == 2160)
        #expect(onM2.first?.fps == 60)
    }
}
