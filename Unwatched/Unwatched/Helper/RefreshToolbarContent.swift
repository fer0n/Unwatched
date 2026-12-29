//
//  RefreshToolbarButton.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct CoreRefreshButton: View {
    @Environment(\.modelContext) var modelContext
    @Environment(RefreshManager.self) var refresher

    var body: some View {
        #if os(macOS)
        // AppKit toolbar menus don't animate symbols; hard reload is in the menu bar.
        Button {
            refreshFromButton()
        } label: {
            icon
        }
        .help(showsFailure ? failureMessage : "refresh")
        .accessibilityLabel("refresh")
        #else
        Menu {
            MenuSection(showsFailure ? failureMessage : nil) {
                Button {
                    Task { @MainActor in
                        await refresh(hardRefresh: true)
                    }
                } label: {
                    Label("hardReload", systemImage: "gearshape.arrow.trianglehead.2.clockwise.rotate.90")
                }
            }
        } label: {
            icon
        } primaryAction: {
            refreshFromButton()
        }
        .accessibilityLabel("refresh")
        #endif
    }

    private var icon: some View {
        Image(systemName: refreshIconName)
            .symbolEffect(.rotate,
                          options: .speed(1.5),
                          isActive: refresher.isLoading)
            .symbolEffect(.pulse,
                          options: .speed(0.8),
                          isActive: refresher.isSyncingIcloud)
            .saturation(refresher.isSyncingIcloud ? 0 : 1)
    }

    private func refreshFromButton() {
        try? modelContext.save()
        Task { @MainActor in
            await refresh()
        }
    }

    /// Stays up while reloading, so a failure that persists doesn't flicker away and back.
    private var showsFailure: Bool {
        refresher.lastRefreshFailed
    }

    private var failureMessage: LocalizedStringKey {
        let total = refresher.totalYoutubeFeedsCount
        let succeeded = total - refresher.failedYoutubeFeedsCount
        let totalPodcasts = refresher.totalPodcastFeedsCount
        let succeededPodcasts = totalPodcasts - refresher.failedPodcastFeedsCount
        guard totalPodcasts > 0 else {
            return "refreshFailedMessage \(succeeded) \(total)"
        }
        return "refreshFailedMessage \(succeeded) \(total) podcasts \(succeededPodcasts) \(totalPodcasts)"
    }

    private var refreshIconName: String {
        showsFailure ? Const.refreshFailedSF : Const.refreshSF
    }

    @MainActor
    private func refresh(hardRefresh: Bool = false) async {
        if refresher.isLoading { return }
        await refresher.refreshAll(hardRefresh: hardRefresh)
    }
}

/// The refresh button outside a toolbar — the macOS pane header renders its own actions.
struct RefreshButton: View {
    var forceNeutral: Bool = false

    var body: some View {
        CoreRefreshButton()
            .if(forceNeutral) {
                $0.tint(.neutralAccentColor)
            }
            .myTint(neutral: true)
    }
}

struct RefreshToolbarContent: ToolbarContent {
    var forceNeutral: Bool = false

    var body: some ToolbarContent {
        if WarningsButton.hasWarnings {
            #if os(iOS)
            // keeps it apart from the undo button, which shares the leading side
            ToolbarSpacer(.fixed, placement: .cancellationAction)
            ToolbarItem(placement: .cancellationAction) {
                WarningsButton()
            }
            #else
            ToolbarItem(placement: .confirmationAction) {
                WarningsButton()
            }
            #if os(macOS)
            ToolbarSpacer(.fixed, placement: .confirmationAction)
            #endif
            #endif
        }
        ToolbarItemGroup(placement: .confirmationAction) {
            RefreshButton(forceNeutral: forceNeutral)
        }
    }
}
