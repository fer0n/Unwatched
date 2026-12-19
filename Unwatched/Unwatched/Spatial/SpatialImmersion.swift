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
    /// The controls' own window in the immersive space: a window gets the system's bar to move it.
    static let controlsWindowID = "spatialVideoControls"
    /// The one controls window: `openWindow` with the same value brings it back rather than a new one.
    static let controlsWindowValue = "controls"

    /// Kept by the window, which can also be closed by hand.
    fileprivate(set) var showsControls = false

    /// Kept by the space itself, which the system can also close.
    fileprivate(set) var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            Self.anchorSound(inFront: isOpen)
            if !isOpen { resumeLeaving() }
        }
    }

    @ObservationIgnored private var leaving: [CheckedContinuation<Void, Never>] = []

    private init() {}

    /// Closes the space, if open, and returns once it's gone and the main window is back: for what
    /// shows in that window or outside the app, like the browser or YouTube's sign-in, which would
    /// otherwise come up in the hidden window, or behind the space.
    func leave() async {
        guard isOpen else { return }
        await withCheckedContinuation { continuation in
            leaving.append(continuation)
            guard leaving.count == 1 else { return }
            // leaving fullscreen closes the space (`SpatialImmersiveContent`)
            UserDefaults.standard.set(false, forKey: Const.hideControlsFullscreen)
            Task {
                // the system may keep it open: go on regardless
                try? await Task.sleep(for: .seconds(3))
                if !leaving.isEmpty {
                    Log.player.warning("spatial: the immersive space didn't close")
                    resumeLeaving()
                }
            }
        }
    }

    private func resumeLeaving() {
        let waiting = leaving
        leaving.removeAll()
        waiting.forEach { $0.resume() }
    }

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

/// The app's immersive space for VR180 and 360° videos, and the window with the controls in it.
struct SpatialImmersiveSpace: SwiftUI.Scene {
    var body: some SwiftUI.Scene {
        ImmersiveSpace(id: SpatialImmersion.spaceID) {
            SpatialImmersiveContent()
        }
        .immersionStyle(selection: .constant(.full), in: .full)

        WindowGroup(id: SpatialImmersion.controlsWindowID, for: String.self) { _ in
            SpatialControlsWindow()
        }
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        // near the body, below the eyes, as visionOS places such panels
        .defaultWindowPlacement { _, _ in WindowPlacement(.utilityPanel) }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

/// The current video's projection, as long as one plays in 3D; closes the space when it stops
/// (another video, 2D, the player gone).
/// Entering it puts the player in fullscreen; leaving fullscreen closes it: back to the window,
/// which leaves fullscreen with it.
/// A pinch on the sphere shows or hides the controls' window.
private struct SpatialImmersiveContent: View {
    @State private var backend = SpatialPlayerBackend.shared
    @State private var immersion = SpatialImmersion.shared
    @AppStorage(Const.hideControlsFullscreen) private var hideControlsFullscreen = false
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let playback = backend.playback, playback.isImmersive {
                ZStack {
                    SpatialImmersiveSurface(playback: playback, onPinch: toggleControls,
                                            onPresentationTimeout: backend.presentationTimedOut)
                        .id(ObjectIdentifier(playback))
                    SpatialImmersiveCaptions()
                }
            } else {
                RealityView { _ in }
            }
        }
        .onAppear {
            immersion.isOpen = true
            // the window, hidden meanwhile, is back in fullscreen as the video was all around
            hideControlsFullscreen = true
            showControls(true)
        }
        .onDisappear {
            immersion.isOpen = false
            showControls(false)
        }
        .onChange(of: backend.playback?.isImmersive == true, initial: true) { _, isImmersive in
            if !isImmersive {
                Task { await dismissImmersiveSpace() }
            }
        }
        .onChange(of: hideControlsFullscreen) { _, fullscreen in
            if !fullscreen {
                Task { await dismissImmersiveSpace() }
            }
        }
    }

    private func toggleControls() {
        showControls(!immersion.showsControls)
    }

    private func showControls(_ show: Bool) {
        if show {
            openWindow(id: SpatialImmersion.controlsWindowID, value: SpatialImmersion.controlsWindowValue)
        } else {
            dismissWindow(id: SpatialImmersion.controlsWindowID, value: SpatialImmersion.controlsWindowValue)
        }
    }
}

/// The player's controls in their own window, while the immersive space is open: the system's bar
/// below it moves it. Closes with the space.
private struct SpatialControlsWindow: View {
    @State private var immersion = SpatialImmersion.shared
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        ImmersiveControls()
            .onAppear { immersion.showsControls = true }
            .onDisappear { immersion.showsControls = false }
            .onChange(of: immersion.isOpen, initial: true) { _, isOpen in
                if !isOpen { dismissWindow() }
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
