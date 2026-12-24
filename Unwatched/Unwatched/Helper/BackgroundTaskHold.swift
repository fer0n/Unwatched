//
//  BackgroundTaskHold.swift
//  Unwatched
//

#if os(iOS)
import UIKit

@MainActor
final class BackgroundTaskHold {
    private var id: UIBackgroundTaskIdentifier = .invalid

    var isHeld: Bool { id != .invalid }

    init(name: String, onExpire: (@MainActor () -> Void)? = nil) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated {
                onExpire?()
                self?.end()
            }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif
