//
//  StoreRecoveryCard.swift
//  Unwatched
//

import SwiftUI
import OSLog
import UnwatchedShared

/// Shown in onboarding after `StoreRecovery` started the library over with sync off.
struct StoreRecoveryCard: View {
    enum Search {
        case searching
        case found(WelcomeBack)
        case noBackup
    }

    let search: Search
    let onRestored: () -> Void
    let onStartFresh: () -> Void
    let onOpenBackupSettings: () -> Void

    @State private var isRestoring = false
    @State private var syncTurnedOn = false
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
            OnboardingCardIcon(systemName: "exclamationmark.triangle.fill", color: .orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("storeRecoveryTitle")
                    .font(.headline)
                backupLine
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        Text("storeRecoveryBody")
            .font(.subheadline)
            .foregroundStyle(.secondary)

        VStack(spacing: 8) {
            if case .found(let welcomeBack) = search {
                OnboardingCardButton("restoreBackup") {
                    restoreLibrary(welcomeBack)
                }
                if welcomeBack.offer != .sameDevice {
                    OnboardingCardButton("welcomeBackTurnOnSync", style: .bordered) {
                        welcomeBack.turnOnSync(loggedAs: "storeRecovery")
                        StoreRecovery.finish()
                        withAnimation { syncTurnedOn = true }
                    }
                }
            }
            OnboardingCardButton("storeRecoveryBackupFile", style: .bordered, action: onOpenBackupSettings)
            OnboardingCardButton("storeRecoveryStartFresh", style: .plain, action: onStartFresh)
        }
        .disabled(isRestoring)
    }

    @ViewBuilder
    private var backupLine: some View {
        switch search {
        case .searching:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("storeRecoverySearching")
            }
        case .found(let welcomeBack):
            welcomeBack.lastBackupLine
        case .noBackup:
            Text("storeRecoveryNoBackup")
        }
    }

    @ViewBuilder
    private var syncTurnedOnContent: some View {
        Text("welcomeBackSyncTurnedOn")
            .font(.headline)
        Text("welcomeBackRestartHint")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        RestartNowButton()
    }

    private func restoreLibrary(_ welcomeBack: WelcomeBack) {
        isRestoring = true
        Task {
            defer { isRestoring = false }
            do {
                try await welcomeBack.restoreLibrary(loggedAs: "storeRecovery")
                onRestored()
            } catch {
                Log.data.error("storeRecovery: restore failed: \(error)")
                Signal.error("backupRestoreFailed")
                failure = error.localizedDescription
            }
        }
    }
}

#Preview {
    VStack {
        StoreRecoveryCard(search: .searching, onRestored: {}, onStartFresh: {}, onOpenBackupSettings: {})
        StoreRecoveryCard(search: .noBackup, onRestored: {}, onStartFresh: {}, onOpenBackupSettings: {})
    }
    .padding()
}
