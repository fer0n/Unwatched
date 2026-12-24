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
#endif
