//
//  DiagnosticReports.swift
//  UnwatchedShared
//

#if os(iOS) || os(macOS) || os(visionOS)
import Foundation
import MetricKit

/// Hang and crash diagnostics from MetricKit, kept for issue reports.
public final class DiagnosticReports: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = DiagnosticReports()
    static let maxFiles = 5
    static let maxAge: TimeInterval = 14 * 24 * 60 * 60

    private static var directory: URL {
        URL.cachesDirectory.appending(path: "Diagnostics", directoryHint: .isDirectory)
    }

    public static func start() {
        MXMetricManager.shared.add(shared)
    }

    public func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let directory = Self.directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var saved = 0
        for payload in payloads {
            guard let summary = Self.summary(of: payload),
                  let json = try? JSONSerialization.data(
                      withJSONObject: JSONSerialization.jsonObject(with: payload.jsonRepresentation())
                  ) else { continue }
            let timestamp = Int(payload.timeStampEnd.timeIntervalSince1970)
            let name = "\(timestamp)-\(UUID().uuidString.prefix(8)).txt"
            let text = Data("\(summary)\n".utf8) + json
            if (try? text.write(to: directory.appending(path: name), options: .atomic)) != nil { saved += 1 }
        }
        Self.prune()
        if saved > 0 { Log.info("MetricKit: saved \(saved) diagnostic payload(s)") }
    }

    public static func reportText() -> String? {
        let texts = recentFiles().compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        return texts.isEmpty ? nil : texts.joined(separator: "\n\n") + "\n"
    }

    private static func summary(of payload: MXDiagnosticPayload) -> String? {
        let hangs = payload.hangDiagnostics ?? []
        let crashes = payload.crashDiagnostics ?? []
        guard !hangs.isEmpty || !crashes.isEmpty else { return nil }
        let end = payload.timeStampEnd.formatted(.iso8601)
        let durations = hangs.map { $0.hangDuration.formatted(.measurement(width: .narrow)) }
        let crashTypes = crashes.map { $0.exceptionType.map { "exception \($0)" } ?? $0.signal.map { "signal \($0)" } ?? "?" }
        let parts = [
            hangs.isEmpty ? nil : "\(hangs.count) hang(s): \(durations.joined(separator: ", "))",
            crashes.isEmpty ? nil : "\(crashes.count) crash(es): \(crashTypes.joined(separator: ", "))"
        ]
        return "--- until \(end): \(parts.compactMap(\.self).joined(separator: "; "))"
    }

    private static func storedNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path())) ?? []).sorted(by: >)
    }

    private static func recentFiles() -> [URL] {
        recentNames(of: storedNames()).map { directory.appending(path: $0) }
    }

    private static func recentNames(of names: [String]) -> [String] {
        let oldest = Date.now.addingTimeInterval(-maxAge).timeIntervalSince1970
        return Array(names
            .filter { name in name.split(separator: "-").first.flatMap { Double($0) }.map { $0 >= oldest } ?? false }
            .prefix(maxFiles))
    }

    private static func prune() {
        let names = storedNames()
        let keep = Set(recentNames(of: names))
        for name in names where !keep.contains(name) {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }
}
#endif
