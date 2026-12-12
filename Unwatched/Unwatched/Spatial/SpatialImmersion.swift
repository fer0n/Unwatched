//
//  SpatialImmersion.swift
//  Unwatched
//

#if os(visionOS)
import OSLog
import RealityKit
import SwiftUI
import UnwatchedShared
import UnwatchedSpatial

/// VR180 and 360° all around: the player window shows them first, as if looking out through it;
/// the immersive space only on request, and only while such a video plays in 3D.
@MainActor
@Observable
final class SpatialImmersion {
    static let shared = SpatialImmersion()
    static let spaceID = "spatialVideo"

    /// The immersive space is up; kept by the space itself, which the system can also close.
    fileprivate(set) var isOpen = false

    private init() {}
}

/// The app's immersive space for VR180 and 360° videos.
struct SpatialImmersiveSpace: SwiftUI.Scene {
    var body: some SwiftUI.Scene {
        ImmersiveSpace(id: SpatialImmersion.spaceID) {
            SpatialImmersiveContent()
        }
        .immersionStyle(selection: .constant(.full), in: .full)
    }
}

/// The current video's projection, as long as one plays in 3D; closes the space when it stops
/// (another video, 2D, the player gone).
private struct SpatialImmersiveContent: View {
    @State private var backend = SpatialPlayerBackend.shared
    @State private var immersion = SpatialImmersion.shared
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        Group {
            if let playback = backend.playback, playback.isImmersive {
                SpatialImmersiveSurface(playback: playback, onPresentationTimeout: backend.presentationTimedOut)
                    .id(ObjectIdentifier(playback))
            } else {
                RealityView { _ in }
            }
        }
        .onAppear { immersion.isOpen = true }
        .onDisappear { immersion.isOpen = false }
        .onChange(of: backend.playback?.isImmersive == true, initial: true) { _, isImmersive in
            if !isImmersive {
                Task { await dismissImmersiveSpace() }
            }
        }
    }
}

/// Into the immersive space and back, in the player's controls; highlighted while it's open. Only
/// for a VR180 or 360° video that plays in 3D.
struct SpatialImmersiveButton: View {
    @State private var backend = SpatialPlayerBackend.shared
    @State private var immersion = SpatialImmersion.shared
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        if backend.playback?.isImmersive == true {
            Toggle("spatialImmersive", systemImage: "visionpro", isOn: isOpen)
                .toggleStyle(.button)
                .help(immersion.isOpen ? "spatialLeaveImmersiveHelp" : "spatialImmersiveHelp")
        }
    }

    /// Follows the space, which the system can also close; switching only asks for it.
    private var isOpen: Binding<Bool> {
        Binding {
            immersion.isOpen
        } set: { open in
            Task {
                if !open {
                    await dismissImmersiveSpace()
                } else if case .error = await openImmersiveSpace(id: SpatialImmersion.spaceID) {
                    Log.player.warning("spatial: the immersive space didn't open")
                }
            }
        }
    }
}
#endif
