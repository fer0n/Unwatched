//
//  ExportData.swift
//  Unwatched
//

import AppIntents
import UnwatchedShared

struct ExportData: AppIntent {
    static var title: LocalizedStringResource { "exportData" }
    static let description = IntentDescription("exportDataDescription")
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "exportFormat", default: .json)
    var format: ExportFormat

    @Parameter(title: "exportKind", default: .all)
    var kind: SubscriptionExportKind

    @Parameter(title: "exportContents", description: "exportContentsDescription")
    var contents: [LibraryContent]?

    @Parameter(title: "watchedSince", description: "watchedSinceDescription")
    var watchedSince: Date?

    static var parameterSummary: some ParameterSummary {
        When(\.$format, .equalTo, .json) {
            Summary("exportData \(\.$kind) \(\.$format)") {
                \.$contents
                \.$watchedSince
            }
        } otherwise: {
            Summary("exportData \(\.$kind) \(\.$format)")
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        Signal.log("Shortcut.ExportData", parameters: ["format": format.rawValue])
        return .result(value: try await file())
    }

    private func file() async throws -> IntentFile {
        switch format {
        case .json:
            let selected = Set(contents ?? [])
            let data = try await LibrarySyncService.export(
                kind: kind,
                contents: selected.isEmpty ? Set(LibraryContent.allCases) : selected,
                watchedSince: watchedSince
            )
            return IntentFile(data: data, filename: "unwatched.json", type: .json)
        case .opml:
            let feeds = try await SubscriptionService.getAllFeedUrls(kind)
            return IntentFile(data: OPMLWriter.data(for: feeds), filename: kind.fileName, type: .opml)
        }
    }
}

enum ExportFormat: String, AppEnum {
    case json, opml

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "exportFormat" }

    static var caseDisplayRepresentations: [ExportFormat: DisplayRepresentation] {
        [
            .json: "exportFormatJson",
            .opml: "exportFormatOpml"
        ]
    }
}

extension SubscriptionExportKind: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "exportKind" }

    static var caseDisplayRepresentations: [SubscriptionExportKind: DisplayRepresentation] {
        [
            .all: "exportSubscriptionsAll",
            .youtube: "exportSubscriptionsYoutube",
            .podcasts: "podcasts"
        ]
    }
}

extension LibraryContent: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "exportContents" }

    static var caseDisplayRepresentations: [LibraryContent: DisplayRepresentation] {
        [
            .subscriptions: "subscriptions",
            .queue: "queue",
            .inbox: "inbox",
            .history: "history",
            .bookmarks: "bookmarkedVideos"
        ]
    }
}
