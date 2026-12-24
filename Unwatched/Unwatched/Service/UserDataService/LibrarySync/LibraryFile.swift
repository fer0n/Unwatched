//
//  LibraryFile.swift
//  Unwatched
//

import Foundation

/// The format is documented in `docs/data-file.md`.
struct LibraryFile: Codable, Sendable {
    static let formatName = "unwatched-data"
    static let currentVersion = 1

    var format = Self.formatName
    var version = Self.currentVersion
    var date: Date
    var subscriptions: [Feed]?
    var media: [Media]?

    enum Kind: String, Codable, Sendable {
        case youtube, podcast
    }

    enum List: String, Codable, Sendable {
        case queue, inbox
        case cleared = "none"
    }

    struct Feed: Codable, Sendable {
        var type: Kind
        var title: String?
        var channelId: String?
        var playlistId: String?
        var feedUrl: URL?
        var subscribed: Bool?
        var exported: ExportedFeed?
    }

    struct Media: Codable, Sendable {
        var id: String
        var type: Kind?
        var title: String?
        var url: URL?
        var mediaUrl: URL?
        var thumbnailUrl: URL?
        var channelTitle: String?
        var channelId: String?
        var playlistId: String?
        var feedUrl: URL?
        var publishedDate: Date?
        var duration: Double?

        var list: List?
        var position: Double?
        var watched: Bool?
        var watchedDate: Date?
        var bookmarked: Bool?
        var bookmarkedDate: Date?
        var exported: Exported?
    }

    /// Left alone by other apps, so the import can tell what they changed.
    struct Exported: Codable, Sendable, Equatable {
        var list: List?
        var position: Double?
        var watchedDate: Date?
        var bookmarkedDate: Date?
    }

    struct ExportedFeed: Codable, Sendable {
        var subscribed: Bool
    }
}

extension LibraryFile {
    private struct Header: Decodable {
        var format: String?
        var version: Int?
    }

    private static let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Self.dateFormat))
        }
        return try encoder.encode(self)
    }

    static func decoded(from data: Data) throws -> LibraryFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = (try? Date(string, strategy: dateFormat)) ?? (try? Date(string, strategy: .iso8601)) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(string)")
        }
        do {
            let header = try decoder.decode(Header.self, from: data)
            guard header.format == formatName else {
                throw LibraryFileError.unsupportedFile
            }
            guard header.version ?? currentVersion <= currentVersion else {
                throw LibraryFileError.newerVersion
            }
            return try decoder.decode(LibraryFile.self, from: data)
        } catch let error as DecodingError {
            throw LibraryFileError.invalid(error.summary)
        }
    }
}

enum LibraryFileError: Error, CustomLocalizedStringResourceConvertible {
    case unsupportedFile
    case newerVersion
    case invalid(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unsupportedFile: "dataFileUnsupported"
        case .newerVersion: "dataFileNewerVersion"
        case .invalid(let reason): "dataFileInvalid \(reason)"
        }
    }
}

private extension DecodingError {
    var summary: String {
        switch self {
        case .keyNotFound(let key, let context):
            Self.path(context.codingPath + [key]) + ": missing"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            [Self.path(context.codingPath), context.debugDescription].filter { !$0.isEmpty }.joined(separator: ": ")
        @unknown default:
            localizedDescription
        }
    }

    static func path(_ keys: [CodingKey]) -> String {
        keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
    }
}
