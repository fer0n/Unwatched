//
//  AirPlayRoute.swift
//  Unwatched
//

#if os(iOS)
import AVFAudio

enum AirPlayRoute {
    /// True for speakers too: the route doesn't tell them from a TV.
    static var isActive: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }
}
#endif
