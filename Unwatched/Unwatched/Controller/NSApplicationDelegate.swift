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
        observeMainWindow()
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

    // SwiftUI must stay the window's delegate, or links and Handoff open another window
    @MainActor
    func observeMainWindow() {
        let groupWindow = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("SwiftUI.WindowGroup<") == true }
        guard mainWindow == nil, let window = groupWindow ?? NSApp.keyWindow ?? NSApp.windows.first else { return }
        mainWindow = window
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowWillClose),
                           name: NSWindow.willCloseNotification, object: window)
        center.addObserver(self, selector: #selector(windowWillEnterFullScreen),
                           name: NSWindow.willEnterFullScreenNotification, object: window)
        center.addObserver(self, selector: #selector(windowWillExitFullScreen),
                           name: NSWindow.willExitFullScreenNotification, object: window)
    }

    @MainActor
    func handleAppear() {
        Log.info("handleAppear")
        observeMainWindow()
    }

    @MainActor @objc
    private func windowWillClose(_ notification: Notification) {
        Log.info("windowWillClose")
        NSApplication.shared.terminate(self)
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

    @MainActor @objc
    private func windowWillEnterFullScreen(_ notification: Notification) {
        Log.info("windowWillEnterFullScreen")
        handleEnterFullscreen()
    }

    @MainActor @objc
    private func windowWillExitFullScreen(_ notification: Notification) {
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
