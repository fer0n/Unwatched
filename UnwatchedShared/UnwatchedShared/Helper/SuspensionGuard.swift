//
//  SuspensionGuard.swift
//  UnwatchedShared
//

import Foundation

/// Keeps the process awake during store work: iOS kills an app suspended holding an app group file lock (0xdead10cc).
public final class SuspensionGuard: Sendable {
    private let finished = DispatchSemaphore(value: 0)

    public init(_ reason: String) {
        #if !os(macOS)
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { [finished] expired in
            if expired {
                Log.data.warning("SuspensionGuard expired: \(reason)")
                finished.signal()
            } else {
                finished.wait()
            }
        }
        #endif
    }

    public func end() {
        finished.signal()
    }

    public static func run<T>(_ reason: String, _ work: () throws -> T) rethrows -> T {
        let hold = SuspensionGuard(reason)
        defer { hold.end() }
        return try work()
    }

    public static func run<T>(_ reason: String, _ work: () async throws -> T) async rethrows -> T {
        let hold = SuspensionGuard(reason)
        defer { hold.end() }
        return try await work()
    }
}
