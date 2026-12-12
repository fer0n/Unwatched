#if os(visionOS)
import AVFoundation
import RealityKit
import UnwatchedStereoCore
import UnwatchedStereoPipeline

/// The stream's projection mesh (VR180, 360°) with the video on its inside, seen from the centre.
@MainActor
enum ProjectionMeshEntity {
    static func make(_ mesh: ProjectionMesh, renderer: AVSampleBufferVideoRenderer,
                     packing: StereoPacking?) throws -> (ModelEntity, VideoPlaybackController) {
        var descriptor = MeshDescriptor(name: "projection")
        descriptor.positions = MeshBuffer(mesh.positions)
        descriptor.textureCoordinates = MeshBuffer(mesh.textureCoordinates)
        descriptor.primitives = .triangles(mesh.triangles)
        var material = VideoMaterial(videoRenderer: renderer)
        // frame-packed samples carry their view packing; the material picks each eye's half
        material.controller.preferredViewingMode = packing == nil ? .mono : .stereo
        material.faceCulling = .none
        let entity = ModelEntity(mesh: try MeshResource.generate(from: [descriptor]), materials: [material])
        return (entity, material.controller)
    }

    /// An opaque black sphere just inside the mesh: hides the video until it shows as it should,
    /// without hiding (and so stalling) the video target.
    static func cover(radius: Float) -> ModelEntity {
        var material = UnlitMaterial(color: .black)
        material.faceCulling = .none
        return ModelEntity(mesh: .generateSphere(radius: radius), materials: [material])
    }
}
#endif
