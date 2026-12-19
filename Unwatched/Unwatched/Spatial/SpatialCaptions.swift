//
//  SpatialCaptions.swift
//  Unwatched
//

#if os(visionOS)
import OSLog
import RealityKit
import SwiftUI
import UnwatchedShared

/// Subtitles for the 3D player, which has none of its own: YouTube's caption track from the raw
/// VISIONOS response, loaded and cached like a transcript (`TranscriptService`). Switched by the
/// player's own captions toggle (`PlayerManager+Captions`).
@MainActor
@Observable
final class SpatialCaptions {
    static let shared = SpatialCaptions()
    /// On or off, for every 3D video.
    static let settingKey = "spatialCaptions"

    /// On or off, for every 3D video; switched by the player's captions toggle.
    var isOn = UserDefaults.standard.bool(forKey: SpatialCaptions.settingKey) {
        didSet { UserDefaults.standard.set(isOn, forKey: Self.settingKey) }
    }
    /// The current video's lines, sorted by start; empty while loading or without captions.
    private(set) var entries: [TranscriptEntry] = []

    var isAvailable: Bool { !entries.isEmpty }
    @ObservationIgnored private var loadedVideoId: String?
    @ObservationIgnored private var trackUrl: String?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// Two lines at most, as YouTube shows them: automatic captions overlap.
    private static let maxLines = 2

    private init() {}

    func load(_ videoId: String) {
        guard videoId != loadedVideoId else {
            if let trackUrl { reportTranscript(trackUrl, videoId: videoId) }
            return
        }
        loadedVideoId = videoId
        trackUrl = nil
        entries = []
        loading?.cancel()
        loading = Task {
            let data = try? await SpatialVideoManager.shared.response(for: videoId)
            let url = await Task.detached { data.flatMap(Self.trackURL) }.value
            guard !Task.isCancelled, loadedVideoId == videoId else { return }
            guard let url else {
                loadedVideoId = nil
                if data != nil { AVPlayerViewModel.shared.confirmNoTranscript(videoId: videoId) }
                return
            }
            trackUrl = url
            reportTranscript(url, videoId: videoId)
            do {
                let loaded = try await TranscriptService.getTranscript(from: url, youtubeId: videoId)
                guard !Task.isCancelled, loadedVideoId == videoId else { return }
                entries = loaded.sorted { $0.start < $1.start }
            } catch {
                if !Task.isCancelled, loadedVideoId == videoId { loadedVideoId = nil }
                Log.player.info("spatial: no captions for \(videoId): \(error.localizedDescription)")
            }
        }
    }

    private func reportTranscript(_ url: String, videoId: String) {
        let player = PlayerManager.shared
        guard player.video?.youtubeId == videoId, player.transcriptUrl == nil else { return }
        player.transcriptUrl = url
    }

    /// What's on screen at `time`, if anything.
    func text(at time: Double) -> String? {
        // the last line that started by now, and those before it that are still on
        var low = 0, high = entries.count
        while low < high {
            let middle = (low + high) / 2
            if entries[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        var lines: [String] = []
        var index = low - 1
        while index >= 0, lines.count < Self.maxLines {
            let entry = entries[index]
            if time < entry.start + entry.duration { lines.insert(entry.text, at: 0) }
            // nothing that started this long ago is still on
            if time - entry.start > 10 { break }
            index -= 1
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The device's language if there's a track in it, a manual one before an automatic one;
    /// otherwise the first track. As the transcript picks it.
    nonisolated private static func trackURL(in data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let captions = root["captions"] as? [String: Any],
              let renderer = captions["playerCaptionsTracklistRenderer"] as? [String: Any],
              let tracks = renderer["captionTracks"] as? [[String: Any]], !tracks.isEmpty else { return nil }
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        let inLanguage = tracks.filter { $0["languageCode"] as? String == language }
        let track = inLanguage.first { $0["kind"] as? String != "asr" } ?? inLanguage.first ?? tracks[0]
        return track["baseUrl"] as? String
    }
}

/// The current line, white on a dark ground, as long as captions are on and the video plays in 3D.
struct SpatialCaptionText: View {
    let fontSize: CGFloat
    @State private var captions = SpatialCaptions.shared
    @State private var backend = SpatialPlayerBackend.shared

    var body: some View {
        if captions.isOn, captions.isAvailable, let playback = backend.playback {
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                if let text = captions.text(at: playback.position) {
                    Text(text)
                        .font(.system(size: fontSize, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, fontSize * 0.5)
                        .padding(.vertical, fontSize * 0.25)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: fontSize * 0.35))
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Captions in the immersive space: 2 m away and 30° below the eyes, out of the middle of the view,
/// facing where the eyes were on entering, and again after each recentering (holding the Digital
/// Crown), which turns the video too. A head anchor is placed once and stays put in the room.
struct SpatialImmersiveCaptions: View {
    @State private var anchor = AnchorEntity(.head, trackingMode: .once)

    private static let attachmentID = "captions"
    /// From the eyes, in metres.
    private static let distance: Float = 2
    /// Below looking straight ahead, in radians: about a quarter of the view's height from its
    /// bottom edge.
    private static let angleBelow: Float = 30 * .pi / 180
    private static var position: SIMD3<Float> { [0, -sin(angleBelow) * distance, -cos(angleBelow) * distance] }

    var body: some View {
        RealityView { content, attachments in
            if let captions = attachments.entity(for: Self.attachmentID) {
                captions.look(at: .zero, from: Self.position, relativeTo: anchor, forward: .positiveZ)
                anchor.addChild(captions)
            }
            content.add(anchor)
        } update: { content, _ in
            // after a recentering: the fresh anchor in place of the old one
            for stale in Array(content.entities) where stale !== anchor {
                content.remove(stale)
            }
            if !content.entities.contains(where: { $0 === anchor }) {
                content.add(anchor)
            }
        } attachments: {
            Attachment(id: Self.attachmentID) {
                SpatialCaptionText(fontSize: 56)
                    .frame(width: 2000)
            }
        }
        .onWorldRecenter { phase in
            guard phase == .ended else { return }
            let fresh = AnchorEntity(.head, trackingMode: .once)
            for child in Array(anchor.children) {
                fresh.addChild(child)
            }
            anchor = fresh
        }
        .onDisappear {
            anchor.children.removeAll()
            anchor.removeFromParent()
        }
    }
}

#endif
