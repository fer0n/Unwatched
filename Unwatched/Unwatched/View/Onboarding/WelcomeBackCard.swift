//
//  WelcomeBackCard.swift
//  Unwatched
//

import SwiftUI
import OSLog
import UnwatchedShared

struct WelcomeBackCard: View {
    let welcomeBack: WelcomeBack
    let onRestored: () -> Void
    let onDismiss: () -> Void

    @State private var syncTurnedOn = false
    @State private var isRestoring = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if syncTurnedOn {
                syncTurnedOnContent
            } else {
                offerContent
            }
        }
        .onboardingCard(failure: $failure)
    }

    @ViewBuilder
    private var offerContent: some View {
        HStack(alignment: .top, spacing: 12) {
            OnboardingCardIcon(systemName: iconName, color: .blue)
            VStack(alignment: .leading, spacing: 1) {
                title.font(.headline)
                welcomeBack.lastBackupLine
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("close", systemImage: "xmark") {
                welcomeBack.dismiss()
                onDismiss()
            }
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
        }

        body(for: welcomeBack.offer)
            .font(.subheadline)
            .foregroundStyle(.secondary)

        VStack(spacing: 8) {
            switch welcomeBack.offer {
            case .syncWasOn, .otherDevice:
                OnboardingCardButton(syncButtonTitle, action: turnOnSync)
                OnboardingCardButton("welcomeBackRestoreInstead", style: .plain, action: restoreLibrary)
            case .sameDevice:
                OnboardingCardButton("restoreBackup", action: restoreLibrary)
                OnboardingCardButton("restoreSettingsFromBackup", style: .bordered, action: restoreSettings)
            }
        }
        .disabled(isRestoring)
    }

    private var iconName: String {
        switch welcomeBack.offer {
        case .syncWasOn: "icloud.fill"
        case .otherDevice(let kind): kind.systemImage
        case .sameDevice: "clock.arrow.circlepath"
        }
    }

    @ViewBuilder
    private var title: some View {
        switch welcomeBack.offer {
        case .syncWasOn:
            Text("welcomeBackLibraryInIcloud")
        case .otherDevice(let kind):
            if let name = kind.productName {
                Text("welcomeBackLibraryOnDevice \(name)")
            } else {
                Text("welcomeBackLibraryOnOtherDevice")
            }
        case .sameDevice:
            Text("welcomeBackFoundBackup")
        }
    }

    private func body(for offer: WelcomeBack.Offer) -> Text {
        switch offer {
        case .syncWasOn: Text("welcomeBackSyncWasOnBody")
        case .otherDevice: Text("welcomeBackOtherDeviceBody")
        case .sameDevice: Text("welcomeBackSameDeviceBody")
        }
    }

    private var syncButtonTitle: LocalizedStringKey {
        guard case .otherDevice(let kind) = welcomeBack.offer else {
            return "welcomeBackTurnOnSync"
        }
        if let name = kind.productName {
            return "welcomeBackSyncWith \(name)"
        }
        return "welcomeBackSyncWithOtherDevice"
    }

    @ViewBuilder
    private var syncTurnedOnContent: some View {
        Text("welcomeBackSyncTurnedOn")
            .font(.headline)

        VStack(alignment: .leading, spacing: 10) {
            checklistRow("welcomeBackSettingsApplied", done: true)
            checklistRow("welcomeBackSyncOnHere", done: true)
            if case .otherDevice(let kind) = welcomeBack.offer {
                if let name = kind.productName {
                    checklistRow("welcomeBackOtherDeviceNext \(name)", done: false)
                } else {
                    checklistRow("welcomeBackOtherDeviceNextGeneric", done: false)
                }
            }
        }
        .font(.subheadline)

        Text("welcomeBackRestartHint")
            .font(.footnote)
            .foregroundStyle(.secondary)

        RestartNowButton()
    }

    private func checklistRow(_ text: LocalizedStringKey, done: Bool) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: done ? "checkmark.circle.fill" : "clock")
                .foregroundStyle(done ? Color.green : Color.secondary)
        }
    }

    private func turnOnSync() {
        welcomeBack.turnOnSync()
        withAnimation { syncTurnedOn = true }
    }

    private func restoreSettings() {
        welcomeBack.restoreSettings()
        onDismiss()
    }

    private func restoreLibrary() {
        isRestoring = true
        Task {
            defer { isRestoring = false }
            do {
                try await welcomeBack.restoreLibrary()
                onRestored()
            } catch {
                fail(error)
            }
        }
    }

    private func fail(_ error: Error) {
        Log.data.error("welcomeBack failed: \(error)")
        Signal.error("backupRestoreFailed")
        failure = error.localizedDescription
    }
}

extension WelcomeBack {
    var lastBackupLine: Text {
        Text("welcomeBackLastBackup \(backupDeviceName) \(backupDate.formatted(.relative(presentation: .named)))")
    }
}
