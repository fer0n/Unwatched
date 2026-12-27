//
//  NowPlayingWidgetImages.swift
//  Unwatched
//

#if os(iOS)
import OSLog
import SwiftUI
import UnwatchedShared
import WidgetKit

@MainActor
enum NowPlayingWidgetImages {
    typealias ChannelColor = NowPlayingWidgetState.ChannelColor

    private static let queueArtworkPixelSize: CGFloat = 200

    private static var artworkLoad: (url: URL, task: Task<Void, Never>)?
    private static var missingArtwork: URL?
    private static var queueArtworkLoad: (queue: [URL], task: Task<Void, Never>)?
    private static var missingQueueArtwork: Set<URL> = []
    private static var colorLoad: (source: String, task: Task<Void, Never>)?
    private static var channelColor: ChannelColor?
    private static var colorlessSource: String?

    static func knownColor(for video: Video, stored: ChannelColor?) -> ChannelColor? {
        let source = colorSource(of: video)
        return [channelColor, stored].compactMap(\.self).first { $0.source == source }
    }

    /// - Parameter isLeavingApp: also loads without a widget, as one may be added next, and retries what failed.
    static func load(for video: Video, needsColor: Bool, isLeavingApp: Bool) {
        loadArtwork(isLeavingApp: isLeavingApp)
        if needsColor {
            loadColor(for: video, isLeavingApp: isLeavingApp)
        }
    }

    private static func isWidgetInstalled(_ family: WidgetFamily? = nil) async -> Bool {
        guard let widgets = try? await WidgetCenter.shared.currentConfigurations() else { return true }
        return widgets.contains { $0.kind == NowPlayingWidgetStore.kind && (family == nil || $0.family == family) }
    }

    // MARK: - Artwork

    /// Keyed by the first URL, even if a fallback delivered the image.
    private static func loadArtwork(isLeavingApp: Bool) {
        let urls = PlayerManager.shared.displayArtworkUrls
        guard artworkLoad?.url != urls.first else { return }
        artworkLoad?.task.cancel()
        artworkLoad = nil
        guard let key = urls.first, !NowPlayingWidgetStore.hasArtwork(for: key),
              isLeavingApp || missingArtwork != key else { return }
        artworkLoad = (key, Task {
            defer {
                if artworkLoad?.url == key { artworkLoad = nil }
            }
            guard isLeavingApp ? true : await isWidgetInstalled() else { return }
            for url in urls {
                let jpeg = await ImageService.jpegData(for: url, maxPixelSize: NowPlayingWidgetStore.artworkPixelSize, quality: 0.8)
                guard !Task.isCancelled else { return }
                guard let jpeg else { continue }
                do {
                    try NowPlayingWidgetStore.saveArtwork(jpeg, for: key)
                    NowPlayingWidgetPublisher.reload()
                } catch {
                    Log.error("nowPlayingWidget: couldn't save the artwork: \(error)")
                }
                return
            }
            missingArtwork = key
        })
    }

    static func loadQueueArtwork(_ queue: [NowPlayingWidgetState.QueueItem], isLeavingApp: Bool) {
        let all = queue.compactMap(\.artworkUrl)
        let urls = all.filter {
            !NowPlayingWidgetStore.hasQueueArtwork(for: $0) && (isLeavingApp || !missingQueueArtwork.contains($0))
        }
        guard !urls.isEmpty, queueArtworkLoad?.queue != all else { return }
        queueArtworkLoad?.task.cancel()
        queueArtworkLoad = (all, Task {
            defer {
                if queueArtworkLoad?.queue == all { queueArtworkLoad = nil }
            }
            guard isLeavingApp ? true : await isWidgetInstalled(.systemLarge) else { return }
            NowPlayingWidgetStore.removeQueueArtwork(except: all)
            var savedAny = false
            for url in urls {
                let jpeg = await ImageService.jpegData(for: url, maxPixelSize: queueArtworkPixelSize, quality: 0.8)
                guard !Task.isCancelled else { return }
                guard let jpeg else {
                    missingQueueArtwork.insert(url)
                    continue
                }
                do {
                    try NowPlayingWidgetStore.saveQueueArtwork(jpeg, for: url)
                    savedAny = true
                } catch {
                    Log.error("nowPlayingWidget: couldn't save queue artwork: \(error)")
                }
            }
            if savedAny { NowPlayingWidgetPublisher.reload() }
        })
    }

    // MARK: - Channel color

    private static func colorSource(of video: Video) -> String? {
        video.channelColorImageUrl.map { "\($0.absoluteString)|\(video.channelColorChoice.rawValue ?? "")" }
    }

    private static func loadColor(for video: Video, isLeavingApp: Bool) {
        guard let imageUrl = video.channelColorImageUrl, let source = colorSource(of: video),
              colorLoad?.source != source, isLeavingApp || colorlessSource != source else { return }
        let choice = video.channelColorChoice
        colorLoad?.task.cancel()
        colorLoad = (source, Task {
            defer {
                if colorLoad?.source == source { colorLoad = nil }
            }
            guard isLeavingApp ? true : await isWidgetInstalled() else { return }
            let light = await color(for: choice, imageUrl: imageUrl, in: .light)
            let dark = await color(for: choice, imageUrl: imageUrl, in: .dark)
            guard !Task.isCancelled else { return }
            guard light != nil || dark != nil else {
                colorlessSource = source
                return
            }
            channelColor = ChannelColor(source: source, light: light, dark: dark)
            NowPlayingWidgetPublisher.publish()
        })
    }

    private static func color(for choice: PageColorChoice, imageUrl: URL, in colorScheme: ColorScheme) async -> Color? {
        let resolver = PageColorResolver(imageCacheManager: .shared, colorScheme: colorScheme)
        if let chosen = resolver.color(for: choice) {
            return chosen
        }
        return await resolver.resolve(imageUrl: imageUrl)
    }
}
#endif
