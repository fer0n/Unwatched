//
//  SendableChannelStatistics.swift
//  UnwatchedShared
//

import Foundation

public struct SendableChannelStatistics: Codable, Sendable {
    public let channelId: String
    public let channelName: String?
    public let entries: [Entry]

    public init(channelId: String, channelName: String? = nil, entries: [Entry]) {
        self.channelId = channelId
        self.channelName = channelName
        self.entries = entries
    }

    public struct Entry: Codable, Sendable {
        public let date: Date
        public let time: TimeInterval
        public let finished: Int?

        public init(date: Date, time: TimeInterval, finished: Int? = nil) {
            self.date = date
            self.time = time
            self.finished = finished
        }
    }
}
