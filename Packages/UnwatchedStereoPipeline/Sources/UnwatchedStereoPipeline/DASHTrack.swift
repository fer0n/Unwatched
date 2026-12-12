import Foundation

public protocol ByteRangeLoading: Sendable {
    func load(_ range: ClosedRange<Int64>) async throws -> Data
}

public enum ByteRangeError: Error, Sendable, Equatable {
    case status(Int)
    case shortRead(expected: Int64, received: Int)
}

/// Range requests against one media URL. YouTube's adaptive URLs answer `Range` with 206.
public struct HTTPByteRangeLoader: ByteRangeLoading {
    let url: URL
    let headers: [String: String]
    let session: URLSession

    public init(url: URL, headers: [String: String], session: URLSession = .shared) {
        self.url = url
        self.headers = headers
        self.session = session
    }

    /// Above this a range is loaded in parallel parts: one connection to googlevideo.com carries
    /// about half of what several do, and a 4K segment is 10–20 MB.
    static let partSize: Int64 = 4_000_000
    static let maxParts = 4

    public func load(_ range: ClosedRange<Int64>) async throws -> Data {
        let length = range.upperBound - range.lowerBound + 1
        guard length > Self.partSize else { return try await loadRetrying(range) }
        let parts = Int(min(Int64(Self.maxParts), (length + Self.partSize - 1) / Self.partSize))
        let partLength = (length + Int64(parts) - 1) / Int64(parts)
        return try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            for part in 0..<parts {
                let start = range.lowerBound + Int64(part) * partLength
                let end = min(range.upperBound, start + partLength - 1)
                group.addTask { (part, try await loadRetrying(start...end)) }
            }
            var loaded = [Data?](repeating: nil, count: parts)
            for try await (part, data) in group { loaded[part] = data }
            var data = Data(capacity: Int(length))
            for part in loaded { data.append(part ?? Data()) }
            return data
        }
    }

    private func loadRetrying(_ range: ClosedRange<Int64>) async throws -> Data {
        var lastError: (any Error)?
        for attempt in 0..<3 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(250 * attempt)) }
            do { return try await loadOnce(range) } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw lastError ?? ByteRangeError.status(0)
    }

    private func loadOnce(_ range: ClosedRange<Int64>) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 206 || status == 200 else { throw ByteRangeError.status(status) }
        let expected = range.upperBound - range.lowerBound + 1
        if status == 200 {
            // A server that ignores Range sends the whole file; slice it, but only if it covers the range.
            guard Int64(data.count) > range.upperBound else { throw ByteRangeError.shortRead(expected: expected, received: data.count) }
            return data.subdata(in: Int(range.lowerBound)..<Int(range.upperBound + 1))
        }
        guard Int64(data.count) == expected else { throw ByteRangeError.shortRead(expected: expected, received: data.count) }
        return data
    }
}

/// A DASH representation the workers can play: an index of segments and their samples.
/// Timestamps of the samples are ticks of `timescale`.
public protocol SegmentedTrack: Sendable {
    var index: MP4SegmentIndex { get }
    var ticksPerSecond: Int32 { get }
    func samples(inSegment number: Int) async throws -> [MP4Sample]
}

/// One fMP4 DASH representation: its init segment, its segment index and its media segments.
public struct DASHTrack: SegmentedTrack {
    public var ticksPerSecond: Int32 { Int32(clamping: info.timescale) }
    public let info: MP4TrackInfo
    public let index: MP4SegmentIndex
    let loader: any ByteRangeLoading

    public static func open(loader: any ByteRangeLoading,
                            initRange: ClosedRange<Int64>, indexRange: ClosedRange<Int64>) async throws -> DASHTrack {
        let info: MP4TrackInfo
        let index: MP4SegmentIndex
        if initRange.upperBound + 1 == indexRange.lowerBound {
            // YouTube puts sidx right after moov: one request for both.
            let data = try await loader.load(initRange.lowerBound...indexRange.upperBound)
            let split = Int(initRange.upperBound - initRange.lowerBound + 1)
            info = try MP4TrackInfo.parse(initSegment: data.prefix(split))
            index = try MP4SegmentIndex.parse(data.suffix(from: data.startIndex + split), fileOffset: indexRange.lowerBound)
        } else {
            async let initData = loader.load(initRange)
            async let indexData = loader.load(indexRange)
            info = try MP4TrackInfo.parse(initSegment: try await initData)
            index = try MP4SegmentIndex.parse(try await indexData, fileOffset: indexRange.lowerBound)
        }
        return DASHTrack(info: info, index: index, loader: loader)
    }

    public func samples(inSegment number: Int) async throws -> [MP4Sample] {
        let segment = index.segments[number]
        let data = try await loader.load(segment.byteRange)
        try Task.checkCancellation()
        return try MP4Fragment.samples(in: data, fileOffset: segment.byteRange.lowerBound, track: info)
    }

    public func seconds(_ ticks: Int64) -> Double { Double(ticks) / Double(info.timescale) }
}
