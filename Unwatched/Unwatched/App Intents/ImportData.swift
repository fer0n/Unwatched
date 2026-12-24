//
//  ImportData.swift
//  Unwatched
//

import AppIntents
import UniformTypeIdentifiers
import UnwatchedShared

struct ImportData: AppIntent {
    static var title: LocalizedStringResource { "importData" }
    static let description = IntentDescription("importDataDescription")
    static var supportedModes: IntentModes { .background }

    @Parameter(
        title: "importDataFile",
        supportedContentTypes: [.data],
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var file: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("importData \(\.$file)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        Signal.log("Shortcut.ImportData")
        let summary = try await LibrarySyncService.importFile(file.data)
        var text = String(localized: "importDataChanged \(summary.changed)")
        if !summary.skipped.isEmpty {
            text += "\n" + String(localized: "importDataSkipped \(summary.skipped.joined(separator: ", "))")
        }
        return .result(value: text)
    }
}
