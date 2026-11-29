//
//  WarningsButton.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct WarningsButton: View {
    @Environment(NavigationManager.self) var navManager
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.openURL) var openURL
    @Environment(\.modelContext) var modelContext

    @State private var showPopover = false
    @State private var showYearReview = false
    @State private var actionOnDismiss: (() -> Void)?

    private static var browserManager: BrowserManager { .shared }
    private static var chapterIssue: ChapterAutomationIssue? { ChapterAutomationStatus.shared.issue }
    private static var podcastTagHint: PodcastTagHint { .shared }
    private static var yearReviewPromo: YearReviewPromo { .shared }

    static var hasWarnings: Bool {
        hasActualWarnings || podcastTagHint.isShown || yearReviewPromo.showsHint
    }

    private static var hasActualWarnings: Bool {
        browserManager.youtubeLoginLost || chapterIssue != nil
    }

    var body: some View {
        Button {
            showPopover = true
        } label: {
            Image(systemName: iconName)
        }
        .accessibilityLabel(accessibilityLabel)
        .font(.footnote)
        .fontWeight(.bold)
        .myTint(neutral: true)
        .popover(isPresented: $showPopover) {
            VStack(alignment: .leading, spacing: 0) {
                if Self.browserManager.youtubeLoginLost {
                    youtubeLoginWarning
                }
                if let issue = Self.chapterIssue {
                    if Self.browserManager.youtubeLoginLost {
                        Divider()
                    }
                    chapterWarning(issue)
                }
                if Self.podcastTagHint.isShown {
                    if Self.hasActualWarnings {
                        Divider()
                    }
                    podcastTagHintContent
                }
                if Self.yearReviewPromo.showsHint {
                    if Self.hasActualWarnings || Self.podcastTagHint.isShown {
                        Divider()
                    }
                    yearReviewHintContent
                }
            }
            .presentationCompactAdaptation(.popover)
            .environment(\.colorScheme, colorScheme)
            // a sheet or window can't be presented while the popover is still dismissing
            .onDisappear {
                actionOnDismiss?()
                actionOnDismiss = nil
            }
        }
        .yearReviewCover(isPresented: $showYearReview)
        .onChange(of: Self.hasWarnings) {
            if !Self.hasWarnings {
                showPopover = false
            }
        }
    }

    private var youtubeLoginWarning: some View {
        WarningPopoverContent(
            systemImage: "person.crop.circle.badge.exclamationmark",
            title: "youtubeLoginLost",
            message: Text("youtubeLoginLostMessage")
        ) {
            Button("dismissHint") {
                Self.browserManager.dismissYoutubeLoginLost()
            }
            .buttonStyle(.bordered)
            Button("youtubeLoginAgain") {
                closeThen {
                    navManager.openBrowser(.url(UrlService.youtubeLoginUrl.absoluteString))
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func chapterWarning(_ issue: ChapterAutomationIssue) -> some View {
        WarningPopoverContent(systemImage: "sparkles", title: issue.title, message: issue.message) {
            if issue.isDismissible {
                Button("dismissHint") {
                    ChapterAutomationStatus.shared.dismiss()
                }
                .buttonStyle(.bordered)
            }
            if let actionTitle = issue.actionTitle {
                Button(actionTitle) {
                    closeThen {
                        issue.resolve(openURL: openURL)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var podcastTagHintContent: some View {
        WarningPopoverContent(
            systemImage: "headphones",
            title: "podcastTagHint",
            message: Text("podcastTagHintMessage")
        ) {
            Button("dismissHint") {
                Self.podcastTagHint.dismiss()
            }
            .buttonStyle(.bordered)
            Button("createTag") {
                Self.podcastTagHint.createTag(in: modelContext)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var iconName: String {
        if Self.hasActualWarnings { return Const.refreshWarningSF }
        if Self.yearReviewPromo.showsHint { return YearReviewPromo.symbol }
        return Const.infoSF
    }

    private var accessibilityLabel: LocalizedStringKey {
        if Self.hasActualWarnings { return "refreshWarning" }
        if Self.yearReviewPromo.showsHint { return "yearReview" }
        return "podcastTagHint"
    }

    private var yearReviewHintContent: some View {
        WarningPopoverContent(
            systemImage: YearReviewPromo.symbol,
            title: "yearReview",
            message: Text("yearReviewHintMessage")
        ) {
            Button("dismissHint") {
                Self.yearReviewPromo.dismissHint()
            }
            .buttonStyle(.bordered)
            Button("yearReviewOpen") {
                closeThen {
                    showYearReview = true
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func closeThen(_ action: @escaping () -> Void) {
        actionOnDismiss = action
        showPopover = false
    }
}
