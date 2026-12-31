//
//  MediaListItemDurationOverlay.swift
//  UnwatchedShared
//

import SwiftUI

public struct MediaListItemDurationOverlay: View {
    let video: VideoData
    let videoDuration: Double?
    let roughDuration: Double?
    let radius: CGFloat
    let padding: CGFloat
    let font: Font

    public init(
        video: VideoData,
        videoDuration: Double?,
        roughDuration: Double?,
        radius: CGFloat,
        padding: CGFloat,
        font: Font = .subheadline
    ) {
        self.video = video
        self.videoDuration = videoDuration
        self.roughDuration = roughDuration
        self.radius = radius
        self.padding = padding
        self.font = font
    }

    public var body: some View {
        ZStack {
            if let start = video.upcomingStartDate {
                upcomingStart(start)
                    .padding(.horizontal, padding)
                    .padding(.vertical, 1)
            } else if video.isYtShort == true {
                Text(verbatim: "#s")
                    .accessibilityElement(children: .ignore)
                    .accessibilityValue("#short")
                    .padding(.horizontal, padding)
                    .padding(.vertical, 1)
            } else if let totalDuration {
                let text = Self.durationText(totalDuration)
                Text(text.colon)
                    .accessibilityElement(children: .ignore)
                    .accessibilityValue(text.label)
                    .padding(.horizontal, padding)
                    .padding(.vertical, 1)
            } else if video.noDuration == true {
                Image(systemName: "dot.radiowaves.left.and.right")
                .accessibilityElement(children: .ignore)
                .accessibilityValue("Live/Upcoming")
                .padding(padding)
            } else if let roughDuration {
                formatRoughDuration(roughDuration)
                    .padding(.horizontal, padding)
                    .padding(.vertical, 1)
            }
        }
        .font(font)
        .foregroundStyle(.primary.opacity(0.9))
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
    
    private var totalDuration: Double? {
        videoDuration ?? video.duration
    }

    private func formatRoughDuration(_ duration: Double) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Text(duration.formattedSecondsColon)
                .foregroundStyle(.primary)
            Image(systemName: "plus")
                .fontWeight(.semibold)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.trailing, -2)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(String(localized: "At least \(Self.accessibilityDuration(duration)) long"))
    }
    
    /// "in 1d"
    private func upcomingStart(_ start: Date) -> some View {
        Text(start.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
            .accessibilityElement(children: .ignore)
            .accessibilityValue(String(localized: "Starts \(start.formatted(date: .abbreviated, time: .shortened))"))
    }

    private final class DurationText {
        let colon: String
        let label: String

        init(_ duration: Double) {
            colon = duration.formattedSecondsColon
            label = String(localized: "\(MediaListItemDurationOverlay.accessibilityDuration(duration)) long")
        }
    }

    /// "4:20" and "4 minutes long", formatted once per duration rather than per row.
    private static func durationText(_ duration: Double) -> DurationText {
        let key = NSNumber(value: duration)
        if let cached = durationTexts.object(forKey: key) {
            return cached
        }
        let text = DurationText(duration)
        durationTexts.setObject(text, forKey: key)
        return text
    }

    private nonisolated(unsafe) static let durationTexts: NSCache<NSNumber, DurationText> = {
        let cache = NSCache<NSNumber, DurationText>()
        cache.countLimit = 2000
        return cache
    }()

    static func accessibilityDuration(_ duration: Double) -> String {
        Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes]))
    }
}
