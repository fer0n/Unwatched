//
//  PackedCoding.swift
//  UnwatchedShared
//

import Foundation

/// Coders for the lists that sync as one record, see `ChapterSet` and `WatchTimeMonth`.
enum PackedCoding {
    /// Sorted keys, so the same content is always the same data and nothing is synced again for no reason.
    static func encode(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan"
        )
        return try? encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan"
        )
        return try? decoder.decode(type, from: data)
    }
}
