//
//  FullscreenControls.swift
//  Unwatched
//

import Foundation

public enum FullscreenControls: Int, Codable, CaseIterable {
    case enabled
    case autoHide
    case disabled
}

@frozen public enum PlayerTypeSetting: String, CaseIterable, Hashable {
    case youtubeEmbedded
    case youtubeEmbeddedMinimal
    case youtubeCustomUI
    case native
    case audio

    /// Used while the user hasn't picked a player type.
    public static let defaultValue: PlayerTypeSetting = .youtubeCustomUI

    /// Plays in the app's own player rather than YouTube's page.
    public var playsNatively: Bool {
        self == .native || self == .audio
    }

    /// The standard embedded YouTube player, with or without minimized overlays.
    public var isYoutubeEmbedded: Bool {
        self == .youtubeEmbedded || self == .youtubeEmbeddedMinimal
    }

    /// Whether the embedded player's overlays/controls should be minimized.
    public var minimalPlayerUI: Bool {
        self == .youtubeEmbeddedMinimal
    }

    /// Whether YouTube's own overlay/controls are blocked so the app's replacement controls take over.
    /// visionOS does this for every embedded player; without embedding the full website is shown,
    /// which always keeps its own controls.
    public func blocksOverlay(embeddingDisabled: Bool) -> Bool {
        !embeddingDisabled && (self == .youtubeCustomUI || Device.isVision)
    }
}
