//
//  ImageService.swift
//  Unwatched
//

import Foundation
import SwiftData
import SwiftUI
import OSLog
import os

public struct ImageService {
    /// Process-wide cache of decoded images, so a cache hit skips re-running `PlatformImage(data:)`.
    /// Cleared on explicit image deletion (see `deleteImages`/`deleteAllImages`/`cleanupImages`).
    public static let decodedImageCache = DecodedImageCache()

    public static func persistImages(
        cache: [String: ImageCacheInfo]
    ) async {
        let container = DataProvider.shared.localCacheContainer
        let context = ModelContext(container)
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: .now) ?? .distantPast
        
        for info in cache.values {
            if info.persistImage == true {
                var color: Color?
                if info.persistColor == true {
                    color = info.color
                }
                let imageCache = CachedImage(info.url, imageData: info.data, color: color)
                if info.persistColor {
                    imageCache.readableColors = info.readableColors
                }
                context.insert(imageCache)
                Log.info("persistImages: saved image \(color == nil ? "+ color " : "")(\(info.url))")
            } else {
                guard let image = getCachedImage(for: info.url, context) else {
                    Log.error("persistImages: couldn't find \(info.url)")
                    continue
                }
                if info.persistColor == true, let color = info.color {
                    Log.info("persistImages: saved color (\(info.url))")
                    image.color = color
                    image.readableColors = info.readableColors
                }
                if (image.lastAccessedOn ?? .distantPast) < twoDaysAgo {
                    image.lastAccessedOn = .now
                    Log.info("persistImages: updated access date (\(info.url))")
                }
            }
        }

        try? context.save()
    }

    public static func storeImages(for infos: [NotificationInfo]) {
        let images = infos.compactMap { info in
            if let sendableVideo = info.video,
               let url = sendableVideo.thumbnailUrl,
               let data = sendableVideo.thumbnailData {
                return (url: url, data: data)
            }
            return nil
        }

        storeImages(images)
    }

    public static func storeImages(_ images: [(url: URL, data: Data)]) {
        guard !images.isEmpty else { return }
        Task.detached {
            await saveImages(images)
        }
    }

    /// The awaitable form, for a caller that hands the URL straight on to a view.
    public static func saveImages(_ images: [(url: URL, data: Data)]) async {
        let container = DataProvider.shared.localCacheContainer
        let context = ModelContext(container)

        for (url, data) in images {
            let image = CachedImage(url, imageData: data)
            context.insert(image)
        }
        try? context.save()
    }

    /// Stores `data` for `url`, dropping anything held for it before — in memory as well as on disk.
    public static func replaceImage(url: URL, data: Data) async {
        let context = ModelContext(DataProvider.shared.localCacheContainer)
        if let existing = getCachedImage(for: url, context) {
            context.delete(existing)
        }
        context.insert(CachedImage(url, imageData: data))
        try? context.save()
        decodedImageCache.removeAll(url: url.absoluteString)
    }

    public static func deleteImages(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            let imageContainer = DataProvider.shared.localCacheContainer
            let context = ModelContext(imageContainer)
            for url in urls {
                decodedImageCache.removeAll(url: url.absoluteString)
                if let image = getCachedImage(for: url, context) {
                    context.delete(image)
                }
            }
            try? context.save()
        }
    }

    public static func getCachedImage(for url: URL, _ modelContext: ModelContext) -> CachedImage? {
        var fetch = FetchDescriptor<CachedImage>(predicate: #Predicate {
            $0.imageUrl == url
        })
        fetch.fetchLimit = 1
        return try? modelContext.fetch(fetch).first
    }

    public static func deleteAllImages() -> Task<(), Error> {
        return Task {
            let imageContainer = DataProvider.shared.localCacheContainer
            let context = ModelContext(imageContainer)
            let fetch = FetchDescriptor<CachedImage>()
            let images = try context.fetch(fetch)
            for image in images {
                context.delete(image)
            }
            decodedImageCache.removeAll()
            try context.save()
        }
    }

    public static func cleanupImages(olderThanDays days: Int) {
        Task.detached {
            let hold = SuspensionGuard("cleanupImages")
            defer { hold.end() }
            do {
                let imageContainer = DataProvider.shared.localCacheContainer
                let context = ModelContext(imageContainer)
                let cutoffDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
                let past = Date.distantPast

                let fetch = FetchDescriptor<CachedImage>(predicate: #Predicate {
                    ($0.lastAccessedOn ?? past) < cutoffDate
                })

                let images = try context.fetch(fetch)
                let count = images.count
                for image in images {
                    if let imageUrl = image.imageUrl {
                        decodedImageCache.removeAll(url: imageUrl.absoluteString)
                    }
                    context.delete(image)
                }
                Log.info("cleanupImages: \(count) images older than \(days) days")
                try context.save()
            } catch {
                Log.error("cleanupImages: \(error)")
            }
        }
    }

    /// The bytes behind an image URL — what the cache holds, or a fresh download.
    public static func imageData(for url: URL) async -> Data? {
        let cached = await Task.detached {
            let context = ModelContext(DataProvider.shared.localCacheContainer)
            return getCachedImage(for: url, context)?.imageData
        }.value
        if let cached {
            return cached
        }
        return try? await loadImageData(url: url)
    }

    #if os(iOS)
    public static func jpegData(for url: URL, maxPixelSize: CGFloat, quality: CGFloat) async -> Data? {
        guard let data = await imageData(for: url) else { return nil }
        return PlatformImage(downsampling: data, maxPixelSize: maxPixelSize)?.jpegData(compressionQuality: quality)
    }
    #endif

    private static let missingUrls = OSAllocatedUnfairLock(initialState: Set<URL>())

    public static func loadImageData(url: URL) async throws -> Data {
        if missingUrls.withLock({ $0.contains(url) }) {
            throw URLError(.badServerResponse)
        }
        let (data, response) = try await URLSession.app.data(from: url)
        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 404 {
            missingUrls.withLock { _ = $0.insert(url) }
            throw URLError(.badServerResponse)
        }
        return data
    }

    public static func blackHorizontalBarsPoints(
        _ size: CGSize
    ) -> [CGPoint] {
        // check if image has a black bar on top and on the bottom
        // → indicates regular video

        // top and bottom of a regular video thumbnail is a black bar
        let width: Double = size.width
        let height: Double = size.height

        let topY: Double = height / 40.0
        let topBottomY: Double = height / 22.0

        let centerX: Double = width / 2.0
        let xDist: Double = width / 4.3

        let points: [CGPoint] = [
            // edge pixels should be in the very corner
            // top      . ° .
            // image
            // bottom   ° . °

            CGPoint(x: centerX, y: topY),
            CGPoint(x: centerX, y: height - topY),

            CGPoint(x: centerX + xDist, y: topBottomY),
            CGPoint(x: centerX - xDist, y: topBottomY),

            CGPoint(x: centerX + xDist, y: height - topBottomY),
            CGPoint(x: centerX - xDist, y: height - topBottomY)
        ]
        return points
    }

    public static func hasBlackHorizontalBars(_ colors: [Color]) -> Bool {
        for color in colors where !color.isBlack {
            return false
        }
        return true
    }

    public static func blackContentBorderPoints(
        _ size: CGSize
    ) -> [CGPoint] {
        // check if image has a black bar on top and on the bottom
        // → indicates regular video

        // top and bottom of a regular video thumbnail is a black bar
        let width: Double = size.width
        let height: Double = size.height

        let topBottomY: Double = height / 3.5

        let centerX: Double = width / 2.0
        let xDist: Double = width / 4.3
        let xGap: Double = width / 20.0

        let points: [CGPoint] = [
            // top      ..   ..
            // image
            // bottom   ..   ..
            // all 4 on the inside are black, all four are not
            // → likely horizontal image with black on top/bottom
            // which leads to black bars even though it's a short

            // if those are black..
            CGPoint(x: centerX - xDist + xGap, y: topBottomY),
            CGPoint(x: centerX + xDist - xGap, y: topBottomY),
            CGPoint(x: centerX - xDist + xGap, y: height - topBottomY),
            CGPoint(x: centerX + xDist - xGap, y: height - topBottomY),

            // ..and those are not black..
            CGPoint(x: centerX - xDist, y: topBottomY),
            CGPoint(x: centerX + xDist, y: topBottomY),
            CGPoint(x: centerX - xDist, y: height - topBottomY),
            CGPoint(x: centerX + xDist, y: height - topBottomY)

            // ..it's likely a black short thumbnail with a horizontal image in the center (streches background)
        ]
        return points
    }

    private static func hasBlackContentBorder(_ colors: [Color]) -> Bool {
        for i in 0..<4 where !colors[i].isBlack {
            return false
        }

        var allowBlackCount = 1
        for i in 4..<8 where colors[i].isBlack {
            allowBlackCount -= 1
            if allowBlackCount < 0 {
                return false
            }
        }
        return true
    }

    public static func isYtShort(_ imageData: Data) -> Bool? {
        #if os(macOS)
        guard let image = NSImage(data: imageData) else {
            return nil
        }
        #else
        guard let image = UIImage(data: imageData) else {
            return nil
        }
        #endif

        let size = image.size
        let blackHorizontalBarsPoints = blackHorizontalBarsPoints(size)
        let blackHorizontalBarsPointsCount = blackHorizontalBarsPoints.count
        let blackContentBorderPoints = blackContentBorderPoints(size)
        let points = blackHorizontalBarsPoints + blackContentBorderPoints

        let colors = image.pixelColors(at: points)
        let blackHorizontalBarsColors = Array(colors[0..<blackHorizontalBarsPointsCount])
        let blackContentBorderColors = Array(colors[blackHorizontalBarsPointsCount..<points.count])

        let hasBlackBars = hasBlackHorizontalBars(blackHorizontalBarsColors)
        if !hasBlackBars {
            return true
        }

        let hasBlackContentBorder = hasBlackContentBorder(blackContentBorderColors)
        if hasBlackContentBorder {
            return true
        }

        return false
    }

    public static func decodedCacheKey(url: URL, maxPixelSize: CGFloat) -> String {
        DecodedImageCache.key(url.absoluteString, Int(decodeSize(for: maxPixelSize)))
    }

    /// Decodes off the main thread, so neither the view update nor the render pass has to.
    ///
    /// Reading the source is what costs — an episode's 3000px cover takes the same tens of milliseconds whether the
    /// result wanted is 1200px or 256px — so a bigger decode of the same URL that's already in the cache is scaled
    /// down instead of decoding again.
    private static func decodeAndCache(_ data: Data, _ url: URL, _ maxPixelSize: CGFloat) -> PlatformImage? {
        let dataKey = url.absoluteString
        let image: PlatformImage?
        if let bigger = decodedImageCache.smallestAtLeast(url: dataKey, maxPixelSize: Int(maxPixelSize)) {
            image = bigger.scaledDown(maxPixelSize: maxPixelSize)
        } else {
            image = PlatformImage(downsampling: data, maxPixelSize: maxPixelSize)?.readyForDisplay()
        }
        guard let image else { return nil }
        decodedImageCache.store(image, url: dataKey, maxPixelSize: Int(maxPixelSize))
        return image
    }

    /// One task per URL-and-size in flight, so the views that want the same picture share a decode rather than each
    /// paying for their own. Two of them do ask at once — the player surface and the mini bar for an audio episode —
    /// and a second decode of a 3000px cover is tens of milliseconds thrown away.
    @MainActor private static var inFlight = [String: Task<(PlatformImage?, ImageCacheInfo), Error>]()

    @MainActor
    public static func getImage(
        _ url: URL,
        _ cacheManager: ImageCacheManager,
        maxPixelSize: CGFloat = Const.maxDecodedImagePixelSize
    ) -> Task<(PlatformImage?, ImageCacheInfo), Error> {
        let maxPixelSize = decodeSize(for: maxPixelSize)
        let dataKey = url.absoluteString
        let decodedKey = decodedCacheKey(url: url, maxPixelSize: maxPixelSize)
        if let running = inFlight[decodedKey] {
            return running
        }
        let cacheInfo = cacheManager[dataKey]
        let decodedImageCache = ImageService.decodedImageCache

        let task = Task.detached {
            // load from memory
            if let cacheInfo {
                return (decodedImageCache[decodedKey] ?? decodeAndCache(cacheInfo.data, url, maxPixelSize), cacheInfo)
            }

            // fetch from DB
            let container = DataProvider.shared.localCacheContainer
            let context = ModelContext(container)
            if let model = ImageService.getCachedImage(for: url, context),
               let imageData = model.imageData {
                let imageInfo = ImageCacheInfo(
                    url: url,
                    data: imageData,
                    color: model.color,
                    readableColors: model.readableColors,
                    persistImage: false,
                    persistColor: false
                )
                return (decodedImageCache[decodedKey] ?? decodeAndCache(imageData, url, maxPixelSize), imageInfo)
            }

            // fetch online
            let imageData = try await ImageService.loadImageData(url: url)
            let imageInfo = ImageCacheInfo(
                url: url,
                data: imageData,
                persistImage: true
            )
            return (decodedImageCache[decodedKey] ?? decodeAndCache(imageData, url, maxPixelSize), imageInfo)
        }

        inFlight[decodedKey] = task
        Task { @MainActor in
            _ = try? await task.value
            inFlight[decodedKey] = nil
        }
        return task
    }

    @MainActor
    public static func getAccentColor(from url: URL, _ imageCacheManager: ImageCacheManager) async -> Task<ImageCacheInfo?, Never> {
        let task = ImageService.getImage(
            url,
            imageCacheManager
        )

        return Task.detached {
            guard let value = try? await task.value else {
                Log.error("getAccentColor failed: \(url)")
                return nil
            }
            var info = value.1

            if info.color == nil {
                let image = value.0
                if let color = image?.extractVibrantAccentColor() {
                    info.color = color
                    info.persistColor = true
                } else {
                    Log.error("getAccentColor: no color for \(url)")
                }
            }
            return info
        }
    }

    @MainActor
    public static func getAccentColorCandidates(
        from url: URL,
        _ imageCacheManager: ImageCacheManager,
        limit: Int = 6
    ) async -> [Color] {
        await colors(from: url, imageCacheManager) { $0.extractVibrantAccentColors(limit: limit) }
    }

    @MainActor
    public static func getDistinctAccentColors(
        from url: URL,
        _ imageCacheManager: ImageCacheManager,
        limit: Int
    ) async -> [Color] {
        await colors(from: url, imageCacheManager) { $0.extractDistinctAccentColors(limit: limit) }
    }

    @MainActor
    private static func colors(
        from url: URL,
        _ imageCacheManager: ImageCacheManager,
        extract: @escaping @Sendable (PlatformImage) -> [Color]
    ) async -> [Color] {
        let task = ImageService.getImage(url, imageCacheManager)
        return await Task.detached {
            guard let image = try? await task.value.0 else { return [] }
            return extract(image)
        }.value
    }
}

// shorts detection
#if os(iOS)
#Preview {
    // no short
    // let url = URL(string: "https://i2.ytimg.com/vi/9pVd8_bjl1o/hqdefault.jpg")!

    // short
    // let url = URL(string: "https://i1.ytimg.com/vi/DW488vU0DfA/hqdefault.jpg")!

    // no short
    // let url = URL(staticString: "https://i3.ytimg.com/vi/bexRHVRVc3s/hqdefault.jpg")

    // no short
    // let url = URL(string: "https://i3.ytimg.com/vi/bexRHVRVc3s/hqdefault.jpg")!
    let url = URL(string: "https://i1.ytimg.com/vi/Pt3dHmQPSCU/hqdefault.jpg")!

    // short
    // let url = URL(string: "https://i4.ytimg.com/vi/skdL0ePqErk/hqdefault.jpg")!

    // short
    // let url = URL(string: "https://i3.ytimg.com/vi/jxmXQcYY1Sw/hqdefault.jpg")!

    let data = try! Data(contentsOf: url)
    let myImage = UIImage(data: data)!
    let imgSize = myImage.size
    let points = ImageService.blackContentBorderPoints(imgSize)

    let isShort = ImageService.isYtShort(data)
    let isShortText = isShort == true ? "YES" : isShort == nil ? "UNKNOWN" : "NO"

    let point = points[7]

    let color = myImage.pixelColors(at: [point])

    let isBlack = color[0].isBlack
    let isBlackText = isBlack == true ? "YES" : "NO"
    let size: CGFloat = 14

    return VStack {
        Image(uiImage: myImage)
            .overlay {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    Circle()
                        .fill(Color.red)
                        .frame(width: size, height: size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .offset(x: -size/2, y: -size/2)
                        .offset(x: point.x, y: point.y)
                }

                Circle()
                    .fill(Color.blue)
                    .frame(width: size, height: size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: -size/2, y: -size/2)
                    .offset(x: point.x, y: point.y)
            }
            .padding()
        Text(verbatim: "IS BLACK: \(isBlackText)")
        Text(verbatim: "COLOR: \(color.debugDescription)")
        Text(verbatim: "IS SHORT: \(isShortText)")
    }
}
#endif
