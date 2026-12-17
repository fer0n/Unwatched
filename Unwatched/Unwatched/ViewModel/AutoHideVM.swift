//
//  AutoHideVM.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

@Observable class AutoHideVM {
    @MainActor
    static let shared: AutoHideVM = {
        AutoHideVM()
    }()

    @ObservationIgnored static let hideAnimation: Animation = .bouncy(duration: 1)

    @ObservationIgnored var hideControlsTask: (Task<(), Never>)?

    private var keepVisibleDict = Set<String>()

    /// Bumped to open `FullscreenChapterDescriptionButton`'s popover from a gesture.
    var descriptionPopoverRequest = 0

    init() {}

    @MainActor
    private var showControlsLocal = false

    /// Restarts the auto-hide timeout without touching observable state: repeated
    /// interactions extend the timeout without invalidating everything observing `showControls`.
    @MainActor
    private func restartHideControlsTask() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            do {
                try await Task.sleep(s: Const.controlsAutoHideDebounce)
                withAnimation(Self.hideAnimation) {
                    showControlsLocal = false
                }
            } catch { }
        }
    }

    @MainActor
    var showControls: Bool {
        showControlsLocal || !keepVisibleDict.isEmpty
    }

    @MainActor
    func reset() {
        showControlsLocal = false
        keepVisibleDict.removeAll()
    }

    @MainActor
    func setShowControls() {
        if !showControlsLocal {
            showControlsLocal = true
        }
        restartHideControlsTask()
    }

    @MainActor
    func openDescriptionPopover() {
        setShowControls()
        descriptionPopoverRequest += 1
    }

    #if os(visionOS)
    private static let visionOSInteraction = "visionOSInteraction"

    /// The controls shown while paused stay once playback starts, until a tap dismisses them.
    @MainActor
    func keepShownUntilDismissed() {
        setKeepVisible(true, Self.visionOSInteraction)
    }
    #endif

    @MainActor
    func handlePlayerInteraction() {
        #if os(visionOS)
        let value = getValue(Self.visionOSInteraction)
        setKeepVisible(!value, Self.visionOSInteraction)
        #else
        setShowControls()
        #endif
    }

    func setKeepVisible(_ value: Bool, _ source: String) {
        guard keepVisibleDict.contains(source) != value else {
            return
        }
        if value {
            keepVisibleDict.insert(source)
        } else {
            // matches the auto-hide fade; the timeout usually expired while the menu was open
            _ = withAnimation(Self.hideAnimation) {
                keepVisibleDict.remove(source)
            }
        }
    }

    func getValue(_ source: String) -> Bool {
        keepVisibleDict.contains(source)
    }

    var keepVisible: Bool {
        get {
            !keepVisibleDict.isEmpty
        }
        set {
            setKeepVisible(newValue, "binding")
        }
    }

    var showDescription: Bool {
        get {
            getValue("description")
        }
        set {
            setKeepVisible(newValue, "description")
        }
    }
}
