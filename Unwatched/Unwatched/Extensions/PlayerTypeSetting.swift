//
//  PlayerTypeSetting.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

extension PlayerTypeSetting {
    /// What the user picked; `PlayerSwitchManager.activeType` is what's on screen.
    static var stored: PlayerTypeSetting {
        let raw = UserDefaults.standard.string(forKey: Const.playerType) ?? ""
        return PlayerTypeSetting(rawValue: raw) ?? .youtubeEmbedded
    }

    static var storedPrevious: PlayerTypeSetting {
        let raw = UserDefaults.standard.string(forKey: Const.previousPlayerType) ?? ""
        return PlayerTypeSetting(rawValue: raw) ?? .youtubeEmbedded
    }

    static var storedBeforeAudio: PlayerTypeSetting {
        let raw = UserDefaults.standard.string(forKey: Const.playerTypeBeforeAudio) ?? ""
        return PlayerTypeSetting(rawValue: raw) ?? storedPrevious
    }

    /// Stores `type`, remembering what it replaces for `toggled`.
    static func select(_ type: PlayerTypeSetting) {
        let current = stored
        guard type != current else { return }
        let defaults = UserDefaults.standard
        if current.usesWebPlayer {
            defaults.set(current.rawValue, forKey: Const.previousPlayerType)
        }
        if current != .audio {
            let standIn = current == .native && defaults.bool(forKey: Const.nativeFallbackActive)
            defaults.set((standIn ? storedPrevious : current).rawValue, forKey: Const.playerTypeBeforeAudio)
        }
        defaults.set(type.rawValue, forKey: Const.playerType)
    }

    var description: String {
        switch self {
        case .youtubeEmbedded: return String(localized: "playerTypeEmbedded")
        case .youtubeEmbeddedMinimal: return String(localized: "playerTypeMinimal")
        case .youtubeCustomUI: return String(localized: "playerTypeCustomUI")
        case .native: return String(localized: "playerTypeNative")
        case .audio: return String(localized: "playerTypeAudio")
        }
    }

    /// Second line in the player's type menu, for what the name alone doesn't tell.
    var menuSubtitle: String? {
        switch self {
        case .native, .audio: return String(localized: "experimental")
        default: return nil
        }
    }

    /// The web player variant this setting loads. Without embedding the full website is used
    /// regardless of the setting; `.native` doesn't use a web player at all.
    ///
    /// On iOS the custom UI adds its own controls over the video; elsewhere blocking YouTube's
    /// overlays is all that's needed, the replacement controls already sit outside the video.
    func webPlayerType(embeddingDisabled: Bool) -> PlayerType {
        if embeddingDisabled {
            return .youtube
        }
        return self == .youtubeCustomUI ? .youtubeCustomUI : .youtubeEmbedded
    }

    /// The web variants share one view and switch via `PlayerWebView.UIMode`, so this is the only
    /// difference that needs a rebuild.
    var usesWebPlayer: Bool {
        !playsNatively
    }

    /// Where a tap on the player type button goes: back from the native player or the audio, else to the native player.
    var toggled: PlayerTypeSetting {
        switch self {
        case .native: return Self.storedPrevious
        case .audio: return Self.storedBeforeAudio
        default: return .native
        }
    }

    var systemImage: String {
        switch self {
        case .youtubeEmbedded: return "play.tv.fill"
        case .youtubeEmbeddedMinimal: return "play.tv.fill"
        case .youtubeCustomUI: return "tv"
        case .native: return "sparkles.tv.fill"
        case .audio: return "headphones"
        }
    }

    var showsIconInTypeMenu: Bool {
        self != .youtubeEmbeddedMinimal
    }
}
