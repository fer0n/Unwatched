//
//  WatchAudioQuality.swift
//  UnwatchedWatch
//

import Foundation
import UnwatchedShared

enum WatchAudioQuality: String {
    case high
    case low

    static let defaultWifi = high
    static let defaultCellular = low

    static func preferred(isMetered: Bool) -> WatchAudioQuality {
        let key = isMetered ? Const.watchAudioQualityCellular : Const.watchAudioQualityWifi
        return UserDefaults.standard.string(forKey: key).flatMap(WatchAudioQuality.init)
            ?? (isMetered ? defaultCellular : defaultWifi)
    }
}
