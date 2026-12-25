//
//  HLSAudioManifest.swift
//  UnwatchedShared
//

import Foundation

private let aacLowComplexity = "mp4a.40.2"
private let aacHighEfficiency = "mp4a.40.5"

/// What the added AAC-LC variant declares: a peak bit rate just above it selects it.
public let hlsAudioOnlyBandwidth = 160_000

/// Appends an audio-only variant playing the AAC-LC group's default rendition, unchanged without one.
public func addingAudioOnlyVariant(to manifest: String) -> String {
    let lines = manifest.components(separatedBy: .newlines)
    var audioCodecs: [String: String] = [:]
    var groupAttributes: [String: String] = [:]
    for line in lines where line.hasPrefix("#EXT-X-STREAM-INF:") {
        guard let group = hlsAttribute("AUDIO", in: line),
              let audio = hlsAudioCodec(in: line) else { continue }
        audioCodecs[group] = audio
        // AVFoundation rejects the master unless every variant names the same subtitle and caption groups
        groupAttributes[group] = ["SUBTITLES", "CLOSED-CAPTIONS"]
            .compactMap { rawHLSAttribute($0, in: line) }
            .map { "," + $0 }
            .joined()
    }
    let byGroup = audioCodecs.sorted { $0.key < $1.key }
    guard let (group, codec) = byGroup.first(where: { $0.value == aacLowComplexity }) ?? byGroup.first else {
        return manifest
    }

    let renditions = lines.filter {
        $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") && hlsAttribute("GROUP-ID", in: $0) == group
    }
    guard let rendition = renditions.first(where: { $0.contains("DEFAULT=YES") }) ?? renditions.first,
          let uri = hlsAttribute("URI", in: rendition) else {
        return manifest
    }

    let bandwidth = codec == aacLowComplexity ? hlsAudioOnlyBandwidth : 64_000
    let attributes = "BANDWIDTH=\(bandwidth),CODECS=\"\(codec)\",AUDIO=\"\(group)\"\(groupAttributes[group] ?? "")"
    let variant = "#EXT-X-STREAM-INF:\(attributes)\n\(uri)"
    let trimmed = manifest.hasSuffix("\n") ? String(manifest.dropLast()) : manifest
    return trimmed + "\n" + variant + "\n"
}

/// Prefers the original language, at ~130 kbps or ~50 kbps. Nil when the audio is muxed with the video.
public func hlsAudioPlaylistURL(in manifest: String, lowBitrate: Bool = false) -> URL? {
    let codec = lowBitrate ? aacHighEfficiency : aacLowComplexity
    let lines = manifest.components(separatedBy: .newlines)
    let codecGroups = Set(
        lines
            .filter { $0.hasPrefix("#EXT-X-STREAM-INF:") && hlsAudioCodec(in: $0) == codec }
            .compactMap { hlsAttribute("AUDIO", in: $0) }
    )
    let renditions = lines.filter {
        $0.hasPrefix("#EXT-X-MEDIA:") && hlsAttribute("TYPE", in: $0) == "AUDIO" && hlsAttribute("URI", in: $0) != nil
    }
    let preferred = renditions.filter { hlsAttribute("GROUP-ID", in: $0).map(codecGroups.contains) == true }
    let candidates = preferred.isEmpty ? renditions : preferred
    let rendition = candidates.first(where: hlsMediaLineIsOriginalAudio)
        ?? candidates.first { hlsAttribute("DEFAULT", in: $0) == "YES" }
        ?? candidates.first
    return rendition.flatMap { hlsAttribute("URI", in: $0) }.flatMap { URL(string: $0) }
}

private func hlsAudioCodec(in line: String) -> String? {
    hlsAttribute("CODECS", in: line)?.split(separator: ",").first { $0.hasPrefix("mp4a") }.map(String.init)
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
