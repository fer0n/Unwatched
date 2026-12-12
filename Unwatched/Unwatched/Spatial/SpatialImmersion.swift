//
//  SpatialImmersion.swift
//  Unwatched
//

#if os(visionOS)
import AVFoundation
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
    fileprivate(set) var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            Self.anchorSound(inFront: isOpen)
        }
    }

    private init() {}

    /// The window is where the sound comes from by default: around the viewer, the video comes
    /// from all sides, so the sound stays where the front of it was on entering, as the video does.
    private static func anchorSound(inFront: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            if inFront {
                try session.setIntendedSpatialExperience(.headTracked(soundStageSize: .large,
                                                                      anchoringStrategy: .front))
            } else {
                try session.setIntendedSpatialExperience(.headTracked(soundStageSize: .automatic,
                                                                      anchoringStrategy: .automatic))
            }
        } catch {
            Log.player.warning("spatial: sound stage not set: \(error.localizedDescription)")
        }
    }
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
                SpatialImmersiveSurface(playback: playback, onPresentationTimeout: backend.presentationTimedOut) {
                    ImmersiveControls()
                }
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

extension View {
    /// The main window's glass, drawn by the app (the window is `.plain`): while the immersive space
    /// is open, the window disappears with its glass and bar, and stays where it was with all its
    /// state. visionOS can't hide a window otherwise.
    func spatialWindowBackground() -> some View {
        modifier(SpatialWindowBackground())
    }
}

private struct SpatialWindowBackground: ViewModifier {
    @State private var immersion = SpatialImmersion.shared

    func body(content: Content) -> some View {
        let hidden = immersion.isOpen
        content
            .opacity(hidden ? 0 : 1)
            .allowsHitTesting(!hidden)
            .glassBackgroundEffect(displayMode: hidden ? .never : .always)
            .persistentSystemOverlays(hidden ? .hidden : .automatic)
    }
}

/// Hides the tab bar while the immersive space is open (`View.spatialHidesTabBar`).
struct SpatialTabBarVisibility: ViewModifier {
    @State private var immersion = SpatialImmersion.shared

    func body(content: Content) -> some View {
        content.toolbarVisibility(immersion.isOpen ? .hidden : .automatic, for: .tabBar)
    }
}

/// The player window's controls, in the immersive space: they need what the window gives them.
private struct ImmersiveControls: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        PlayerControlsOrnament()
            .environment(PlayerManager.shared)
            .environment(NavigationManager.shared)
            .environment(ImageCacheManager.shared)
            .environment(\.originalColorScheme, colorScheme)
            .modelContainer(DataProvider.shared.container)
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
