//
//  HLSMasterLoader.swift
//  UnwatchedShared
//

#if !os(watchOS)
import AVFoundation

/// Hands AVPlayer an HLS master rewritten by `rewrite`. Only the master passes through here: the
/// variant playlists it lists are absolute https URLs, which AVPlayer loads directly.
public final class HLSMasterLoader: NSObject, AVAssetResourceLoaderDelegate {
    private static let scheme = "unwatched-hls"
    private static let queue = DispatchQueue(label: "HLSMasterLoader")
    nonisolated(unsafe) private static var delegateKey: UInt8 = 0
    private let headers: [String: String]
    private let rewrite: @Sendable (String) -> String

    private init(headers: [String: String], rewrite: @escaping @Sendable (String) -> String) {
        self.headers = headers
        self.rewrite = rewrite
    }

    public static func asset(
        for master: URL,
        headers: [String: String] = [:],
        rewrite: @escaping @Sendable (String) -> String
    ) -> AVURLAsset {
        let options = ["AVURLAssetHTTPHeaderFieldsKey": headers]
        guard let url = master.replacingScheme(with: scheme) else { return AVURLAsset(url: master, options: options) }
        let asset = AVURLAsset(url: url, options: options)
        let loader = HLSMasterLoader(headers: headers, rewrite: rewrite)
        // the resource loader holds its delegate weakly; the asset keeps it alive
        objc_setAssociatedObject(asset, &delegateKey, loader, .OBJC_ASSOCIATION_RETAIN)
        asset.resourceLoader.setDelegate(loader, queue: queue)
        return asset
    }

    /// The https URL behind an asset made here; other assets' own URL.
    public static func streamURL(of asset: AVURLAsset) -> URL {
        isRewritten(asset) ? asset.url.replacingScheme(with: "https") ?? asset.url : asset.url
    }

    public static func isRewritten(_ asset: AVAsset?) -> Bool {
        (asset as? AVURLAsset)?.url.scheme == scheme
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url, url.scheme == Self.scheme,
              let master = url.replacingScheme(with: "https") else {
            return false
        }

        var request = URLRequest(url: master)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        URLSession.app.dataTask(with: request) { data, response, error in
            if let error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let data, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                loadingRequest.finishLoading(with: URLError(.badServerResponse, userInfo: ["status": status]))
                return
            }
            let manifest = Data(self.rewrite(String(decoding: data, as: UTF8.self)).utf8)
            if let info = loadingRequest.contentInformationRequest {
                info.contentType = "public.m3u-playlist"
                info.contentLength = Int64(manifest.count)
                info.isByteRangeAccessSupported = false
            }
            loadingRequest.dataRequest?.respond(with: manifest)
            loadingRequest.finishLoading()
        }.resume()
        return true
    }
}

private extension URL {
    func replacingScheme(with scheme: String) -> URL? {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = scheme
        return components.url
    }
}

/// Appends an audio-only variant playing the AAC-LC group's default rendition, unchanged without one.
/// YouTube's masters have none, so with nothing on screen AVPlayer keeps downloading video; with one
/// it can drop to audio by itself, within the same item.
public func addingAudioOnlyVariant(to manifest: String) -> String {
    let lines = manifest.components(separatedBy: .newlines)
    var audioCodecs: [String: String] = [:]
    var groupAttributes: [String: String] = [:]
    for line in lines where line.hasPrefix("#EXT-X-STREAM-INF:") {
        guard let group = hlsAttribute("AUDIO", in: line),
              let codecs = hlsAttribute("CODECS", in: line),
              let audio = codecs.split(separator: ",").first(where: { $0.hasPrefix("mp4a") }) else { continue }
        audioCodecs[group] = String(audio)
        // AVFoundation rejects the master unless every variant names the same subtitle and caption groups
        groupAttributes[group] = ["SUBTITLES", "CLOSED-CAPTIONS"]
            .compactMap { rawHLSAttribute($0, in: line) }
            .map { "," + $0 }
            .joined()
    }
    let byGroup = audioCodecs.sorted { $0.key < $1.key }
    guard let (group, codec) = byGroup.first(where: { $0.value == "mp4a.40.2" }) ?? byGroup.first else {
        return manifest
    }

    let renditions = lines.filter {
        $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") && hlsAttribute("GROUP-ID", in: $0) == group
    }
    guard let rendition = renditions.first(where: { $0.contains("DEFAULT=YES") }) ?? renditions.first,
          let uri = hlsAttribute("URI", in: rendition) else {
        return manifest
    }

    let bandwidth = codec == "mp4a.40.2" ? 160_000 : 64_000
    let attributes = "BANDWIDTH=\(bandwidth),CODECS=\"\(codec)\",AUDIO=\"\(group)\"\(groupAttributes[group] ?? "")"
    let variant = "#EXT-X-STREAM-INF:\(attributes)\n\(uri)"
    let trimmed = manifest.hasSuffix("\n") ? String(manifest.dropLast()) : manifest
    return trimmed + "\n" + variant + "\n"
}

/// `NAME=value` as written, quotes included.
private func rawHLSAttribute(_ name: String, in line: String) -> String? {
    guard let match = line.range(of: "[:,]\(name)=(\"[^\"]*\"|[^,]*)", options: .regularExpression) else {
        return nil
    }
    return String(line[match].dropFirst())
}

private func hlsAttribute(_ name: String, in line: String) -> String? {
    guard let raw = rawHLSAttribute(name, in: line) else { return nil }
    let value = raw.dropFirst(name.count + 1)
    return value.hasPrefix("\"") ? String(value.dropFirst().dropLast()) : String(value)
}
#endif
