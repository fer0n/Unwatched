//
//  VideoStatsFormat.swift
//  UnwatchedShared
//

import Foundation

public enum VideoStatsFormat {
    public static func views(_ count: Int) -> String {
        if count < 1_000 {
            return String(localized: "\(count) views")
        }
        return String(localized: "\(compact(count)) views")
    }

    public static func likes(_ count: Int) -> String {
        if count < 1_000 {
            return String(localized: "\(count) likes")
        }
        return String(localized: "\(compact(count)) likes")
    }

    public static func comments(_ count: Int) -> String {
        if count < 1_000 {
            return String(localized: "\(count) comments")
        }
        return String(localized: "\(compact(count)) comments")
    }

    public static func replies(_ count: Int) -> String {
        if count < 1_000 {
            return String(localized: "\(count) replies")
        }
        return String(localized: "\(compact(count)) replies")
    }

    public static func compact(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName))
    }
}
