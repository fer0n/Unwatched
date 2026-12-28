//
//  ChapterMarks.swift
//  UnwatchedShared
//

import SwiftUI

public protocol ChapterMark {
    var startTime: Double { get }
    var isActive: Bool { get }
    var knownDuration: Double? { get }
}

extension SendableChapter: ChapterMark {
    public var knownDuration: Double? { duration }
}

extension WatchRemoteChapter: ChapterMark {
    public var knownDuration: Double? { nil }
}

extension NowPlayingWidgetState.Chapter: ChapterMark {
    public var knownDuration: Double? { nil }
}

/// Cuts chapter gaps and inactive chapters out of a progress bar, which needs a `compositingGroup`.
public struct ChapterMarks<Chapter: ChapterMark>: View {
    private static var minGapDistance: CGFloat { 3 }

    private let chapters: [Chapter]
    private let size: CGSize
    private let duration: Double

    public init(sortedChapters: [Chapter], size: CGSize, duration: Double) {
        chapters = sortedChapters
        self.size = size
        self.duration = duration
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if duration > 0 {
                let gapWidth: CGFloat = size.width < CGFloat(chapters.count) * 10 ? 1 : 2
                let gaps = gaps
                ForEach(Array(chapters.enumerated()), id: \.element.startTime) { index, chapter in
                    let start = position(of: chapter.startTime)
                    if !chapter.isActive {
                        cutout
                            .frame(width: max(0, end(ofChapterAt: index) - start), height: size.height / 2)
                            .offset(x: start)
                    }
                    if gaps.contains(index) {
                        cutout
                            .frame(width: gapWidth, height: size.height)
                            .offset(x: start - gapWidth / 2)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private var cutout: some View {
        Color.white.blendMode(.destinationOut)
    }

    private var gaps: Set<Int> {
        var gaps: Set<Int> = []
        var last = -CGFloat.infinity
        for index in chapters.indices where chapters[index].startTime > 0 {
            let start = position(of: chapters[index].startTime)
            guard start - last >= Self.minGapDistance else { continue }
            gaps.insert(index)
            last = start
        }
        return gaps
    }

    private func position(of time: Double) -> CGFloat {
        time / duration * size.width
    }

    private func end(ofChapterAt index: Int) -> CGFloat {
        let chapter = chapters[index]
        if let length = chapter.knownDuration {
            return position(of: chapter.startTime + length)
        }
        return index + 1 < chapters.count ? position(of: chapters[index + 1].startTime) : size.width
    }
}
