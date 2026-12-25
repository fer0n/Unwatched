//
//  NetworkCostProbe.swift
//  UnwatchedWatch
//

import Foundation
import os

/// Reads the network off a request: watchOS keeps `NWPathMonitor` unsatisfied until audio is streaming (TN3135).
final class NetworkCostProbe: NSObject, URLSessionTaskDelegate {
    private let metered = OSAllocatedUnfairLock(initialState: false)

    var isMetered: Bool { metered.withLock { $0 } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let last = metrics.transactionMetrics.last else { return }
        let isMetered = last.isCellular || last.isExpensive || last.isConstrained
        metered.withLock { $0 = isMetered }
    }
}
