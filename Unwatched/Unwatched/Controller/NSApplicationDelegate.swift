//
//  AppDelegateMac.swift
//  Unwatched
//

#if os(macOS)
import Foundation
import AppKit
import OSLog
import UnwatchedShared
import UserNotifications

class AppDelegate: NSObject,
                   NSApplicationDelegate,
                   ObservableObject,
                   NSWindowDelegate,
                   UNUserNotificationCenterDelegate {
    weak var mainWindow: NSWindow?
    private var isFlushingForTermination = false

    @MainActor override init() {
        super.init()
        // before the model container exists, so its setup event isn't missed
        CloudKitExportTracker.shared.start()
    }

    /// Waits for CloudKit to export the final saves before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Log.info("applicationShouldTerminate")
        // the pending reply finishes the quit
        guard !isFlushingForTermination else { return .terminateCancel }
        guard DataProvider.shared.openFailure == nil else { return .terminateNow }
        isFlushingForTermination = true
        PlayerManager.shared.pause()
        hideUntilTerminated(sender)
        Task { @MainActor in
            await SetupView.handleAppClosed().value
            await CloudKitExportTracker.shared.waitForPendingExport(timeout: .seconds(10))
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @MainActor
    private func hideUntilTerminated(_ app: NSApplication) {
        // terminate() blocks until the reply, so a closing window would otherwise stay up
        for window in app.windows {
            window.orderOut(nil)
        }
        app.setActivationPolicy(.accessory)
    }

    func applicationWillTerminate(_ notification: Notification) {
        Log.info("applicationWillTerminate start")
        guard DataProvider.shared.openFailure == nil else { return }
        let isFakePip = UserDefaults.standard.bool(forKey: Const.isFakePip)
        if isFakePip, let window = mainWindow {
            // Save pip position for next pip session, but don't overwrite the regular window frame
            UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: Const.fakePipWindowFrame)
        } else {
            persistWindowFrame()
        }
        Log.info("applicationWillTerminate done")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("applicationDidFinishLaunching")
        Signal.setup()
        setupWindowDelegate()
        guard DataProvider.shared.openFailure == nil else { return }

        restoreWindowFrame()
        handleFullscreenOnLaunch()
        MenuHighlightSuppressor.start()
        UNUserNotificationCenter.current().delegate = self
        ChapterAutomation.setup()

        SetupView.onLaunch()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        ChapterAutomation.isAutomationNotification(notification) ? .banner : []
    }

    @MainActor
    func setupWindowDelegate() {
        if mainWindow == nil {
            mainWindow = NSApp.keyWindow ?? NSApp.windows.first
            mainWindow?.delegate = self
        }
    }

    @MainActor
    func handleAppear() {
        Log.info("handleAppear")
        setupWindowDelegate()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        Log.info("windowShouldClose")
        NSApplication.shared.terminate(self)
        return true
    }

    @MainActor
    func restoreWindowFrame() {
        Log.info("restoreWindowFrame")
        let isFakePip = UserDefaults.standard.bool(forKey: Const.isFakePip)
        if isFakePip,
           let frameString = UserDefaults.standard.string(forKey: Const.fakePipWindowFrame) {
            let frame = NSRectFromString(frameString)
            if frame.size != .zero {
                mainWindow?.setFrame(frame, display: true)
            }
            mainWindow?.level = .floating
            mainWindow?.contentMinSize = NSSize(width: 200, height: 112)
        } else if let frameDescription = UserDefaults.standard.string(forKey: Const.mainWindowFrame) {
            mainWindow?.setFrame(from: frameDescription)
        }
    }

    @MainActor
    func persistWindowFrame() {
        Log.info("persistWindowFrame")
        if let mainWindow {
            UserDefaults.standard.set(mainWindow.frameDescriptor, forKey: Const.mainWindowFrame)
        }
    }

    // A pinned fullscreen toolbar is its own window over the top 52pt, on top of SidebarPage's header
    func window(
        _ window: NSWindow,
        willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions = []
    ) -> NSApplication.PresentationOptions {
        proposedOptions.union([.autoHideToolbar, .autoHideMenuBar])
    }

    @MainActor
    func windowWillEnterFullScreen(_ notification: Notification) {
        Log.info("windowWillEnterFullScreen")
        handleEnterFullscreen()
    }

    @MainActor
    func windowWillExitFullScreen(_ notification: Notification) {
        Log.info("windowWillExitFullScreen")
        NavigationManager.shared.toggleSidebar(show: true)
        NavigationManager.shared.isMacosFullscreen = false
    }

    @MainActor
    func handleEnterFullscreen() {
        Log.info("handleEnterFullscreen")
        NavigationManager.shared.toggleSidebar(show: false)
        NavigationManager.shared.isMacosFullscreen = true
    }

    @MainActor
    func handleFullscreenOnLaunch() {
        Log.info("handleFullscreenOnLaunch")
        let isFullscreen = mainWindow?.styleMask.contains(.fullScreen) == true
        if isFullscreen {
            handleEnterFullscreen()
        }
    }
}

#endif
