//
//  BackgroundProgressBar.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct PlayerScrubber: View {
    @Namespace var namespace

    @Environment(PlayerManager.self) var player

    @State private var dragOffset: CGFloat = 0
    @State private var initialDragPosition: CGFloat?
    @State private var viewSize: CGSize = .zero
    @State private var isInactive: Bool = false
    @State private var isGestureActive = false
    @State private var gestureScrubberWidth: CGFloat = 0
    @State private var cachedChapters: [SendableChapter] = []
    @State private var cachedChapterTimes: [Double] = []
    @State private var cachedSnapTimeThreshold: Double = 0
    @State private var snappedChapterTime: Double?
    @State private var lastFill = FillPosition()
    @State private var offScreenTime: Double?

    private static let minAnimatedStep: CGFloat = 1

    init(
        height: CGFloat? = nil,
        inlineTime: Bool = false,
        translucent: Bool = false,
        showBackground: Bool = true,
        fillColor: Color = .foregroundGray,
        trackColor: Color = .white,
        timeColor: Color = .secondary,
        verticalHitSlop: CGFloat = 5,
        showThumbnailPreview: Bool = false,
        onScrubbingChanged: ((Bool) -> Void)? = nil
    ) {
        self.inlineTime = inlineTime
        self.scrubberHeight = height ?? 20
        self.translucent = translucent
        self.showBackground = showBackground
        self.fillColor = fillColor
        self.trackColor = trackColor
        self.timeColor = timeColor
        self.verticalHitSlop = verticalHitSlop
        self.showThumbnailPreview = showThumbnailPreview
        self.onScrubbingChanged = onScrubbingChanged
    }

    let inlineTime: Bool
    let translucent: Bool
    let showBackground: Bool
    let fillColor: Color
    let trackColor: Color
    let timeColor: Color
    /// When true, this scrubber drives the shared storyboard preview shown over the video
    /// (`ScrubberThumbnailProvider.shared`), so the overlay and inline bars control the same one.
    let showThumbnailPreview: Bool
    var onScrubbingChanged: ((Bool) -> Void)?
    let scrubbingPadding: CGFloat = 8
    let inactiveHeight: CGFloat = 150
    /// Extra vertical touch area added on each side of the scrubber without affecting layout.
    let verticalHitSlop: CGFloat

    let enableTapScrubbing: Bool = Device.isMac
    var scrubberHeight: CGFloat
    let chapterSnapPixels: CGFloat = 5

    var body: some View {
        let boundedPosition = getWithinBounds(draggedScrubberWidth, maxValue: scrubberWidth)
        let currentScrubberPosition = boundedPosition
        let fillStep = lastFill.step(to: currentScrubberPosition)

        VStack(spacing: 1) {
            if !inlineTime {
                HStack {
                    Text(formattedCurrentTime)
                        // the elapsed time jumps a second at a time; animating it smears the digits
                        .animation(nil, value: formattedCurrentTime)
                        .matchedGeometryEffect(id: "currentTime", in: namespace)

                    Spacer()

                    Text(formattedRemainingTime)
                        .animation(nil, value: formattedRemainingTime)
                        .matchedGeometryEffect(id: "remainingTime", in: namespace)
                }
                .padding(.horizontal, scrubbingPadding)
                .foregroundStyle(timeColor)
                .font(.caption.monospacedDigit())
            }

            HStack {
                if inlineTime {
                    Text(formattedCurrentTime)
                        .animation(nil, value: formattedCurrentTime)
                        .foregroundStyle(timeColor)
                        .font(.caption.monospacedDigit())
                        .fixedSize()
                        .matchedGeometryEffect(id: "currentTime", in: namespace)
                }

                ZStack {
                    if translucent {
                        trackColor
                            .opacity(0.4)
                    } else {
                        trackColor
                            .opacity(isGestureActive ? 0.15 : 0.1)
                    }
                }
                .onSizeChange { geometry in
                    viewSize = geometry
                }
                .overlay {
                    if let video = player.video,
                       let total = video.duration {

                        // a scale rather than a width, so animating it skips layout
                        fillColor
                            .opacity(isGestureActive ? 0.8 : 0.6)
                            .scaleEffect(
                                x: scrubberWidth > 0 ? currentScrubberPosition / scrubberWidth : 0,
                                anchor: .leading
                            )
                            // a new video snaps into place
                            .transaction(value: player.video?.youtubeId) { $0.animation = nil }
                            .transaction(value: offScreenTime == nil) { $0.animation = nil }
                            // keeps the snappier animation a web player seek brings along
                            .transaction(value: playbackTime) { transaction in
                                guard transaction.animation == nil, !isGestureActive else { return }
                                guard fillStep >= Self.minAnimatedStep else { return }
                                transaction.animation = .playbackTick
                            }

                        ProgressBarChapterIndicators(
                            video: player.video,
                            height: currentScrubberHeight,
                            width: scrubberWidth,
                            duration: total
                        )
                        .transaction(value: player.video?.youtubeId) { $0.animation = nil }
                    }
                }
                .compositingGroup()
                .frame(height: currentScrubberHeight)
                .clipShape(clipShape)
                .shadow(color: Color.black.opacity(0.15), radius: 4)
                #if os(visionOS)
                .contentShape(.hoverEffect, .capsule)
                .hoverEffect()
                #else
                .apply {
                if showBackground {
                $0.playerControlBackground(in: clipShape)
                } else {
                $0
                }
                }
                #endif
                .frame(height: scrubberHeight)
                #if os(macOS)
                .modifier(ScrubberHoverTracking(enabled: showThumbnailPreview, hitSlop: verticalHitSlop))
                #else
                .padding(.vertical, verticalHitSlop)
                #endif
                .contentShape(Rectangle())
                #if os(visionOS)
                .overlay {
                    let anchor = CGPoint(
                        x: currentScrubberPosition,
                        y: -currentScrubberHeight / 3
                    )

                    CurrentChapterPopup(
                        isVisible: isGestureActive,
                        chapterTitle: (player.currentChapterPreview?.title ?? player.currentChapter?.title),
                        currentTime: formattedCurrentTime,
                        anchor: anchor
                    )
                }
                #endif
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: enableTapScrubbing ? .local : .global)
                        .onChanged(handleChanged)
                        .onEnded(handleEnded)
                )
                .disabled(isDisabled)
                .padding(.vertical, -verticalHitSlop)
                #if os(iOS) || os(visionOS)
                .animation(.default.speed(2), value: currentScrubberHeight)
                #endif

                if inlineTime {
                    Text(formattedRemainingTime)
                        .animation(nil, value: formattedRemainingTime)
                        .foregroundStyle(timeColor)
                        .font(.caption.monospacedDigit())
                        .fixedSize()
                        .matchedGeometryEffect(id: "remainingTime", in: namespace)
                }
            }
        }
        .sensoryFeedback(
            Const.sensoryFeedback,
            trigger: initialDragPosition
        ) { $1 != nil }
        .sensoryFeedback(Const.sensoryFeedback, trigger: isGestureActive)
        .sensoryFeedback(Const.sensoryFeedback, trigger: snappedChapterTime) { old, new in
            new != nil && old != new
        }
        .onScrollVisibilityChange(threshold: 0.01) { isVisible in
            offScreenTime = isVisible ? nil : player.currentTime
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "playerScrubber"))
        .accessibilityAdjustableAction(handleAccessibilitySpeedChange)
        .accessibilityValue(currentTime?.formattedSecondsColon ?? "")
        .task(id: showThumbnailPreview ? player.video?.youtubeId : nil) {
            guard showThumbnailPreview else { return }
            ScrubberThumbnailProvider.shared.load(videoId: player.video?.youtubeId)
        }
    }

    var currentScrubberHeight: CGFloat {
        scrubberHeight - (isGestureActive ? 0 : 2)
    }

    var clipShape: some Shape {
        Capsule()
    }

    var isDisabled: Bool {
        player.video?.duration == nil
    }

    var scrubberWidth: CGFloat {
        max(0, viewSize.width)
    }

    var currentScrubberWidth: CGFloat {
        getCurrentPosition() ?? 0
    }

    /// The time currently targeted by the gesture, snapped to a nearby chapter.
    /// The raw position is mapped to time using the cached `gestureScrubberWidth`
    /// so the time stays stable while the track resizes (e.g. the inline time
    /// gaining a digit). Returns nil when not actively scrubbing.
    var scrubbingTime: Double? {
        guard isGestureActive, !isInactive else { return nil }
        let rawPosition = (initialDragPosition ?? currentScrubberWidth) + dragOffset
        guard let rawTime = getTimeFromPosition(rawPosition),
              let duration = player.video?.duration else { return nil }
        let snapped = snapToChapter(rawTime)
        return Double(getWithinBounds(CGFloat(snapped), maxValue: CGFloat(duration)))
    }

    var draggedScrubberWidth: CGFloat {
        if isInactive { return currentScrubberWidth }
        // Render the fill from the (snapped) time against the *live* width so it
        // stays aligned with the chapter indicators even as the track resizes.
        if let scrubbingTime, let duration = player.video?.duration, duration > 0 {
            return CGFloat(scrubbingTime / duration) * scrubberWidth
        }
        return (initialDragPosition ?? currentScrubberWidth) + dragOffset
    }

    var currentTime: Double? {
        scrubbingTime ?? playbackTime
    }

    /// Following every tick while hidden hitches the description page's scrolling
    private var playbackTime: Double? {
        offScreenTime ?? player.currentTime
    }

    var formattedRemainingTime: String {
        guard let duration = player.video?.duration else { return "" }
        // rounded separately so both labels tick together
        let elapsed = (currentTime ?? 0).rounded(.toNearestOrEven)
        let remaining = max(duration.rounded(.toNearestOrEven) - elapsed, 0)
        return "-\(formatTime(remaining))"
    }

    var formattedCurrentTime: String {
        guard player.video != nil, let currentTime else { return "" }
        return formatTime(currentTime)
    }

    private func formatTime(_ time: Double) -> String {
        #if os(visionOS)
        time.getFormattedSecondsColon(player.video?.duration ?? time)
        #else
        time.formattedSecondsColon
        #endif
    }

    func handleAccessibilitySpeedChange(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment:
            _ = player.seekForward(15)
        case .decrement:
            _ = player.seekBackward(15)
        default:
            break
        }
    }

    func handleChanged(_ value: DragGesture.Value) {
        isGestureActive = true
        let isClickStart = enableTapScrubbing && initialDragPosition == nil
        if initialDragPosition == nil {
            gestureScrubberWidth = scrubberWidth
            cachedChapters = player.video?.sortedChapterData ?? []
            cachedChapterTimes = cachedChapters.map(\.startTime)
            let duration = player.video?.duration ?? 1
            cachedSnapTimeThreshold = Double(chapterSnapPixels / scrubberWidth) * duration
            onScrubbingChanged?(true)
            if showThumbnailPreview { ScrubberThumbnailProvider.shared.isScrubbing = true }
            if enableTapScrubbing {
                if value.translation == .zero {
                    // Initial click - move to clicked position
                    let position = max(0, min(value.location.x, scrubberWidth))
                    if let duration = player.video?.duration,
                       let newTime = getTimeFromPosition(position) {
                        let floatDuration = CGFloat(duration)
                        let cleanedTime = Double(getWithinBounds(newTime, maxValue: floatDuration))
                        let snappedTime = snapToChapter(cleanedTime)
                        player.seek(to: snappedTime)
                        player.currentTime = snappedTime
                        player.handleChapterChange()
                        if showThumbnailPreview { ScrubberThumbnailProvider.shared.previewTime = snappedTime }
                    }
                }
                // Set initial position for dragging
                let position = max(0, min(value.location.x, scrubberWidth))
                initialDragPosition = position
            } else {
                initialDragPosition = getCurrentPosition()
            }
            isInactive = true
        } else {
            isInactive = value.translation.height.magnitude > inactiveHeight
        }

        dragOffset = value.translation.width

        if isInactive {
            player.currentChapterPreview = nil
            if showThumbnailPreview && !isClickStart { ScrubberThumbnailProvider.shared.previewTime = nil }
            snappedChapterTime = nil
        } else if let snappedTime = currentTime {
            player.setCurrentChapterPreview(at: snappedTime, in: cachedChapters)
            if showThumbnailPreview { ScrubberThumbnailProvider.shared.previewTime = snappedTime }
            let isSnapped = cachedChapterTimes.contains { abs($0 - snappedTime) < 0.01 }
            snappedChapterTime = isSnapped ? snappedTime : nil
        }
    }

    func handleEnded(_ value: DragGesture.Value) {
        if !isInactive, let snappedTime = currentTime {
            player.seek(to: snappedTime)
            player.currentTime = snappedTime
            player.handleChapterChange()
        }

        player.currentChapterPreview = nil
        if showThumbnailPreview { ScrubberThumbnailProvider.shared.endScrubbing() }
        #if os(macOS)
        // no hover events arrive during a drag; pick up where the pointer was released
        if showThumbnailPreview, ScrubberHoverState.shared.location != nil {
            let hitArea = CGRect(x: 0, y: 0, width: scrubberWidth, height: scrubberHeight + 2 * verticalHitSlop)
            ScrubberHoverState.shared.location = hitArea.contains(value.location) ? value.location.x : nil
        }
        #endif
        initialDragPosition = nil
        isInactive = false
        isGestureActive = false
        dragOffset = 0
        cachedChapters = []
        cachedChapterTimes = []
        cachedSnapTimeThreshold = 0
        snappedChapterTime = nil
        onScrubbingChanged?(false)
    }
}

extension PlayerScrubber {
    func snapToChapter(_ time: Double) -> Double {
        guard !cachedChapterTimes.isEmpty, cachedSnapTimeThreshold > 0 else { return time }
        guard let closest = cachedChapterTimes.min(by: { abs($0 - time) < abs($1 - time) }),
              abs(closest - time) <= cachedSnapTimeThreshold else { return time }
        return closest
    }

    func getWithinBounds(_ value: CGFloat, maxValue: CGFloat? = nil) -> CGFloat {
        let lowerBound = max(value, 0)
        if let maxValue {
            return min(maxValue, lowerBound)
        }
        return lowerBound
    }

    func getCurrentPosition() -> CGFloat? {
        if let elapsed = playbackTime,
           let video = player.video,
           let total = video.duration {
            return (elapsed / total) * scrubberWidth
        }
        return nil
    }

    func getTimeFromPosition(_ position: CGFloat) -> Double? {
        let width = isGestureActive ? gestureScrubberWidth : scrubberWidth
        if width > 0, let video = player.video, let total = video.duration {
            return Double(position / width) * total
        }
        return nil
    }
}

// a class, so updating it from `body` invalidates nothing
private final class FillPosition {
    private var value: CGFloat = 0

    func step(to position: CGFloat) -> CGFloat {
        defer { value = position }
        return abs(position - value)
    }
}

#Preview {
    let player = PlayerManager.getDummy()
    player.currentTime = 140

    return PlayerScrubber()
        .frame(width: 300, height: 150)
        .environment(player)
}
