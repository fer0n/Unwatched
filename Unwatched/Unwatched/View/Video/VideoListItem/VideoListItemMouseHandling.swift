//
//  VideoListItemMouseHandling.swift
//  Unwatched
//

#if os(macOS)
import SwiftUI
import UnwatchedShared

enum VideoListItemMouseArea: Hashable {
    case play, source, details
}

struct VideoListItemMouseAreasKey: PreferenceKey {
    static let defaultValue: [VideoListItemMouseArea: Anchor<CGRect>] = [:]

    static func reduce(
        value: inout [VideoListItemMouseArea: Anchor<CGRect>],
        nextValue: () -> [VideoListItemMouseArea: Anchor<CGRect>]
    ) {
        value.merge(nextValue()) { current, _ in current }
    }
}

extension View {
    /// Marks the part of a video row that a click maps to `area`; the rest of the row is `.details`
    func videoListItemMouseArea(_ area: VideoListItemMouseArea) -> some View {
        transformAnchorPreference(key: VideoListItemMouseAreasKey.self, value: .bounds) { $0[area] = $1 }
    }
}

/// NSViews render as placeholders inside drawingGroup, so clicks and hover are handled out here
struct VideoListItemMouseHandling: ViewModifier {
    let onClick: (VideoListItemMouseArea) -> Void

    @State private var hovered: VideoListItemMouseArea?

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(VideoListItemMouseAreasKey.self) { anchors in
                GeometryReader { proxy in
                    let frames = anchors.mapValues { proxy[$0] }
                    ZStack(alignment: .topLeading) {
                        if hovered == .play, let rect = frames[.play] {
                            PlayHoverHighlight(rect: rect)
                        }
                        if hovered == .source, let rect = frames[.source] {
                            SourceHoverHighlight(rect: rect)
                        }
                        TapHandler { location in
                            hovered = nil
                            onClick(Self.area(at: location, in: frames))
                        } onHover: { location in
                            let area = location.map { Self.area(at: $0, in: frames) }
                            if area != hovered {
                                hovered = area
                            }
                        }
                    }
                    .animation(.easeOut(duration: 0.12), value: hovered == .play)
                }
            }
    }

    private static func area(
        at location: CGPoint,
        in frames: [VideoListItemMouseArea: CGRect]
    ) -> VideoListItemMouseArea {
        if frames[.source]?.contains(location) == true { return .source }
        if frames[.play]?.contains(location) == true { return .play }
        return .details
    }
}

private struct PlayHoverHighlight: View {
    let rect: CGRect

    var body: some View {
        RoundedRectangle(cornerRadius: Const.videoCornerRadius)
            .fill(.black.opacity(0.25))
            .overlay {
                Image(systemName: "play.fill")
                    .font(.title)
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
            }
            .hoverHighlightFrame(rect)
            .transition(.opacity)
    }
}

private struct SourceHoverHighlight: View {
    let rect: CGRect

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(.primary.opacity(0.16))
            .hoverHighlightFrame(rect.insetBy(dx: -4, dy: -1))
    }
}

private extension View {
    func hoverHighlightFrame(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
    }
}

// workaround: .tapGesture breaks .onMove on macOS
class TapHandlerView: NSView {
    var onTap: (CGPoint) -> Void
    var onHover: (CGPoint?) -> Void

    init(onTap: @escaping (CGPoint) -> Void, onHover: @escaping (CGPoint?) -> Void) {
        self.onTap = onTap
        self.onHover = onHover
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // top-left origin, matching SwiftUI's coordinates
    override var isFlipped: Bool { true }

    private func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseMoved(with event: NSEvent) {
        onHover(location(of: event))
    }

    override func mouseEntered(with event: NSEvent) {
        onHover(location(of: event))
    }

    override func mouseExited(with event: NSEvent) {
        onHover(nil)
    }

    override func scrollWheel(with event: NSEvent) {
        onHover(nil)
        super.scrollWheel(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onHover(nil)
        super.rightMouseDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        onHover(nil)
        var keepOn = true
        var hasDraggedBeyondThreshold = false
        let startLocation = event.locationInWindow

        // Use a mouse-tracking loop as otherwise mouseUp events are not delivered
        while keepOn {
            guard let nextEvent = self.window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) else { continue }

            switch nextEvent.type {
            case .leftMouseDragged:
                if !hasDraggedBeyondThreshold {
                    let deltaX = abs(nextEvent.locationInWindow.x - startLocation.x)
                    let deltaY = abs(nextEvent.locationInWindow.y - startLocation.y)
                    if deltaX > 3 || deltaY > 3 {
                        hasDraggedBeyondThreshold = true
                        super.mouseDown(with: event)
                        keepOn = false
                    }
                }

            case .leftMouseUp:
                onTap(location(of: event))
                keepOn = false
                return

            default: break
            }
        }
    }
}

struct TapHandler: NSViewRepresentable {
    let onTap: (CGPoint) -> Void
    let onHover: (CGPoint?) -> Void

    func makeNSView(context: Context) -> TapHandlerView {
        TapHandlerView(onTap: onTap, onHover: onHover)
    }

    func updateNSView(_ nsView: TapHandlerView, context: Context) {
        nsView.onTap = onTap
        nsView.onHover = onHover
    }
}
#endif
