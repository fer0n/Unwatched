//
//  MenuOnPlay.swift
//  Unwatched
//

import Foundation

/// What starting playback does to the menu sheet (the sidebar on macOS).
@frozen public enum MenuOnPlay: Int, Codable, CaseIterable, Sendable {
    case hide = 0
    /// Lowers the sheet to the player controls detent, leaving the video at full width above it.
    case lower = 1
    case nothing = 2

    /// No controls detent without a sheet
    public static var defaultValue: MenuOnPlay {
        #if os(macOS) || os(visionOS)
        .hide
        #else
        .lower
        #endif
    }

    /// The options that do something different on this platform.
    public static var options: [MenuOnPlay] {
        #if os(macOS) || os(visionOS)
        [.hide, .nothing]
        #else
        allCases
        #endif
    }

    public var description: String {
        switch self {
        case .hide:
            String(localized: "menuOnPlayHide")
        case .lower:
            String(localized: "menuOnPlayLower")
        case .nothing:
            String(localized: "menuOnPlayNothing")
        }
    }

    public static var setting: MenuOnPlay {
        guard let rawValue = UserDefaults.standard.value(forKey: Const.menuOnPlay) as? Int,
              let value = MenuOnPlay(rawValue: rawValue) else {
            return defaultValue
        }
        return value.supported
    }

    /// A backup from another platform can carry an option this one doesn't offer.
    public var supported: MenuOnPlay {
        Self.options.contains(self) ? self : .hide
    }
}
