import AVFoundation
import Network
import UnwatchedShared

enum StreamHeaders {
    /// UA the CDN accepts for an HLS manifest signed by `client`:
    ///  • iOS client HLS → Chrome/Web UA unlocks higher-quality variants
    ///  • VisionOS HLS   → its own Safari UA
    ///  • all other HLS  → iOS UA
    /// Shared by the playback loop and the prefetch so the two can't drift apart.
    static func hlsUserAgent(forClient client: String) -> String {
        switch client {
        case "iOS":       return InnerTubeClients.Web.userAgent
        case "VisionOS":  return InnerTubeClients.VisionOS.userAgent
        default:          return InnerTubeClients.iOS.userAgent
        }
    }

    static func hls(forClient client: String) -> [String: String] {
        [
            "User-Agent": hlsUserAgent(forClient: client),
            "Origin": "https://www.youtube.com",
            "Referer": "https://www.youtube.com/"
        ]
    }
}

extension AVPlayer {
    static func forPlayback() -> AVPlayer {
        let player = AVPlayer()
        #if os(iOS)
        // a TV that would only mirror the screen (cable or AirPlay) gets the video itself
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        #endif
        return player
    }

    /// Never heard, and never takes over an AirPlay receiver.
    static func forWarming() -> AVPlayer {
        let player = AVPlayer()
        player.isMuted = true
        #if !os(visionOS)
        player.allowsExternalPlayback = false
        #endif
        return player
    }
}

enum HLSAsset {
    /// On iOS the master gains an audio-only variant for the screen off, except while AirPlaying:
    /// a receiver can't load the rewritten master.
    static func make(master: URL, headers: [String: String]) -> AVURLAsset {
        #if os(iOS)
        if !AirPlayRoute.isActive {
            return HLSMasterLoader.asset(for: master, headers: headers, rewrite: addingAudioOnlyVariant)
        }
        #endif
        return AVURLAsset(url: master, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    }
}

enum StreamQualityHelper {
    static let bitRateCaps: [Int: Double] = [
        2160: 45_000_000,
        1440: 20_000_000,
        1080: 15_000_000,
        720: 8_000_000,
        480: 4_000_000
    ]

    static func peakBitRate(for height: Int) -> Double {
        if let exact = bitRateCaps[height] { return exact }
        let lower = bitRateCaps.keys.sorted().last(where: { $0 <= height }) ?? 480
        return bitRateCaps[lower] ?? 4_000_000
    }

    static func videoQualities(from info: PlayerInfo, muxedOnly: Bool = false) -> [(height: Int, label: String)] {
        var best: [Int: Int] = [:]
        for fmt in info.formats where fmt.height > 0 && fmt.mimeType.hasPrefix("video/") && !fmt.mimeType.contains("vp09") {
            if muxedOnly && !fmt.mimeType.contains(", ") { continue }
            best[fmt.height] = max(best[fmt.height] ?? 0, fmt.fps)
        }
        return menuOptions(best.sorted { $0.key > $1.key }.map { (height: $0.key, fps: $0.value) })
    }

    /// Auto, then each quality, highest first; none with less than two to pick from.
    static func menuOptions(_ qualities: [(height: Int, fps: Int)]) -> [(height: Int, label: String)] {
        guard qualities.count > 1 else { return [] }
        let options = qualities.map { quality -> (height: Int, label: String) in
            (quality.height, quality.fps > 30 ? "\(quality.height)p\(quality.fps)" : "\(quality.height)p")
        }
        return [(height: 0, label: String(localized: "qualityAuto"))] + options
    }

    /// The choices of the Wi-Fi and mobile data quality settings, 0 for automatic.
    static let preferenceOptions = [0, 2160, 1440, 1080, 720, 480, 360]

    /// The cap the settings ask for on the network in use, 0 for automatic. The setting names the
    /// short side; YouTube's heights are a portrait video's long side.
    static func preferredHeight(aspectRatio: Double) -> Int {
        let cap = preferredCap
        guard cap > 0, aspectRatio > 0, aspectRatio < 1 else { return cap }
        return Int((Double(cap) / aspectRatio).rounded())
    }

    /// The quality setting for the network in use, 0 for automatic.
    static var preferredCap: Int {
        let key = NetworkCost.isMetered ? Const.nativeQualityCellular : Const.nativeQualityWifi
        return UserDefaults.standard.integer(forKey: key)
    }

    /// The menu entry a cap of `height` ends up on: the best variant within it, else the smallest.
    /// Auto when it doesn't limit anything.
    static func menuHeight(forCap height: Int, in qualities: [(height: Int, label: String)]) -> Int {
        let heights = qualities.map(\.height).filter { $0 > 0 }
        guard height > 0, let highest = heights.max(), height < highest else { return 0 }
        return heights.filter { $0 <= height }.max() ?? heights.min() ?? 0
    }

    /// Caps an HLS item's variants.
    static func apply(height: Int, to item: AVPlayerItem) {
        if height == 0 {
            item.preferredMaximumResolution = .zero
            item.preferredPeakBitRate = 0
        } else {
            item.preferredMaximumResolution = CGSize(width: Double(height) * 4, height: Double(height))
            item.preferredPeakBitRate = peakBitRate(for: height)
        }
    }
}

enum NetworkCost {
    static let pathChanged = Notification.Name("NetworkCostPathChanged")

    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { _ in NotificationCenter.default.post(name: pathChanged, object: nil) }
        monitor.start(queue: DispatchQueue(label: "NetworkCost"))
        return monitor
    }()

    static func warmUp() { _ = monitor }

    static var isMetered: Bool {
        let path = monitor.currentPath
        return path.isExpensive || path.isConstrained
    }

    /// `nil` until the monitor's first update, and offline.
    static var networkId: String? {
        let path = monitor.currentPath
        guard let interface = path.availableInterfaces.first else { return nil }
        let gateways = path.gateways.map { "\($0)" }.sorted()
        return ([interface.name] + gateways).joined(separator: " ")
    }

    static var isOffline: Bool {
        monitor.currentPath.status == .unsatisfied
    }
}
