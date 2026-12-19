import Foundation
import simd
import Testing
import UnwatchedStereoCore
@testable import UnwatchedStereoPipeline

struct ImmersiveLayoutTests {
    private func layout(_ name: String) throws -> ImmersiveLayout {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "webm", subdirectory: "Fixtures"))
        return try ImmersiveLayout.layout(webMInit: Data(contentsOf: url))
    }

    private func check(_ mesh: ProjectionMesh) {
        #expect(mesh.triangles.count.isMultiple(of: 3))
        #expect(mesh.triangles.allSatisfy { Int($0) < mesh.positions.count })
        #expect(mesh.textureCoordinates.allSatisfy { (-0.001...1.001).contains($0.x) && (-0.001...1.001).contains($0.y) })
    }

    @Test func youTubesVR180IsASideBySideHemisphere() throws {
        let layout = try layout("vr180-init")
        #expect(layout.packing == .sideBySide)
        #expect(layout.isHemisphere)
        let mesh = try #require(layout.mesh)
        #expect(mesh.positions.count >= 100)
        check(mesh)
    }

    /// YouTube warps VR180 towards the centre: it is not a plain half-equirectangular picture,
    /// so visionOS's native half-equirectangular projection would distort it.
    @Test func youTubesVR180MeshIsDenserInTheCentreThanEquirectangular() throws {
        let mesh = try #require(try layout("vr180-init").mesh)
        let equator = zip(mesh.positions, mesh.textureCoordinates).filter { abs($0.1.y - 0.5) < 0.02 && $0.1.x > 0.5 }
        let nearCentre = try #require(equator.min { $0.1.x < $1.1.x })
        let azimuth = atan2(nearCentre.0.x, -nearCentre.0.z) * 180 / .pi
        let halfEquirectangular = (nearCentre.1.x - 0.5) * 180
        #expect(azimuth < halfEquirectangular * 0.6)
    }

    @Test func youTubes360MeshIsAnEquiAngularCubemap() throws {
        let layout = try layout("eac360-init")
        #expect(layout.packing == nil)
        #expect(!layout.isHemisphere)
        let mesh = try #require(layout.mesh)
        #expect(mesh.positions.count == 6402)
        #expect(mesh.positions.allSatisfy { max(abs($0.x), abs($0.y), abs($0.z)) > 0.99 })
        check(mesh)
    }

    @Test func stereo360MeshKeepsItsSideBySidePacking() throws {
        let layout = try layout("eac360-3d-init")
        #expect(layout.packing == .sideBySide)
        #expect(!layout.isHemisphere)
    }

    @Test func plainEquirectangularBecomesAGeneratedSphere() throws {
        let layout = try layout("equi360-3d-init")
        #expect(layout.packing == .topBottom)
        #expect(!layout.isHemisphere)
        let mesh = try #require(layout.mesh)
        check(mesh)
        // Straight ahead is the middle of the picture, as in a parsed mesh.
        let ahead = try #require(zip(mesh.positions, mesh.textureCoordinates).first { $0.1 == SIMD2(0.5, 0.5) })
        #expect(simd_distance(ahead.0, SIMD3(0, 0, -1)) < 1e-5)
    }

    @Test func aTruncatedMeshFailsInsteadOfReadingPastTheEnd() {
        var payload = Data([0, 0, 0, 0, 0, 0, 0, 0])
        payload.append(contentsOf: Array("raw ".utf8))
        payload.append(contentsOf: [0, 0, 0, 20] + Array("mesh".utf8) + [0, 0, 0, 9])
        #expect(throws: (any Error).self) { try ProjectionMesh.parse(mshp: payload) }
    }
}
