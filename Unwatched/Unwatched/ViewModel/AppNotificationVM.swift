//
//  AppNotificationVM.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

@Observable class AppNotificationVM {
    var isPresented: Bool = false
    var currentNotification: AppNotificationData?
    var isLoading: Bool = false
    private var hideTask: Task<Void, Never>?
    private var showTask: Task<Void, Never>?
    @ObservationIgnored private var isHeld = false

    @MainActor
    func show(_ notification: AppNotificationData) {
        Task {
            await handleShow(notification)
        }
    }

    @MainActor
    func show(_ title: String, isError: Bool = false) {
        Task {
            await handleShow(
                AppNotificationData(
                    title: LocalizedStringKey(title),
                    isError: isError,
                    icon: isError ? Const.errorSF : nil,
                    timeout: isError ? 4 : 3,
                    )
            )
        }
    }

    @MainActor
    func show(_ defaultNotification: DefaultNotification) {
        Task {
            await handleShow(defaultNotification.notification)
        }
    }

    @MainActor
    func handleShow(_ notification: AppNotificationData) async {
        hideTask?.cancel()
        await showTask?.value

        if isPresented {
            withAnimation(.spring()) {
                currentNotification = notification
            }
        } else {
            currentNotification = notification

            showTask = Task {
                await withCheckedContinuation { continuation in
                    withAnimation(.spring(), completionCriteria: .removed) {
                        isPresented = true
                    } completion: {
                        continuation.resume()
                    }
                }
            }
        }

        scheduleHide()
    }

    @MainActor
    func setHeld(_ held: Bool) {
        isHeld = held
        scheduleHide()
    }

    @MainActor
    private func scheduleHide() {
        hideTask?.cancel()
        guard !isHeld, let timeout = currentNotification?.timeout, timeout > 0 else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled else { return }

            withAnimation(.spring()) {
                self.isPresented = false
            }
        }
    }
}
