//
//  JSONSearch.swift
//  UnwatchedShared
//

import Foundation

/// Finds keys at any depth, for responses whose nesting changes often
enum JSONSearch {
    static func first(_ key: String, in object: Any) -> Any? {
        if let dict = object as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values {
                if let found = first(key, in: value) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = first(key, in: value) { return found }
            }
        }
        return nil
    }

    static func all(_ key: String, in object: Any) -> [Any] {
        if let dict = object as? [String: Any] {
            return (dict[key].map { [$0] } ?? []) + dict.values.flatMap { all(key, in: $0) }
        } else if let array = object as? [Any] {
            return array.flatMap { all(key, in: $0) }
        }
        return []
    }
}
