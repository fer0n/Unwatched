//
//  ProgressBar.swift
//  UnwatchedShared
//

import SwiftUI

public extension EnvironmentValues {
    @Entry var pageThemeColor: Color?
}

struct ProgressBar: View {
    static let fillDuration = 0.4

    @AppStorage(Const.themeColor) var theme = ThemeColor()
    @Environment(\.pageThemeColor) var pageThemeColor

    let color: Color?
    let width: Double?
    let barHeight: CGFloat
    /// How much of the bar an in-flight download has filled, drawn neutrally underneath the playback progress.
    let downloadWidth: Double?
    /// Track kept around a capsule fill.
    let fillInset: CGFloat

    init(
        _ color: Color?,
        _ width: Double?,
        _ height: CGFloat,
        downloadWidth: Double? = nil,
        fillInset: CGFloat = 0
    ) {
        self.color = color
        self.width = width
        self.barHeight = height
        self.downloadWidth = downloadWidth
        self.fillInset = fillInset
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .bottomLeading) {
                #if os(visionOS)
                Color.primary.opacity(0.6)
                #else
                Color.clear.overlay(.thinMaterial)
                #endif
                if fillInset > 0 {
                    downloadOverlay
                        .clipShape(Capsule())
                        .padding(fillInset)
                    insetFill
                } else {
                    downloadOverlay
                    flatFill
                }
            }
            .frame(height: barHeight)
        }
    }

    private var fillColor: Color {
        color ?? pageThemeColor ?? theme.color
    }

    private var insetFill: some View {
        fillColor
            .frame(width: max(0, (width ?? 0) - fillInset * 2), height: max(0, barHeight - fillInset * 2))
            .clipShape(Capsule())
            .padding(fillInset)
    }

    private var flatFill: some View {
        HStack(spacing: 0) {
            fillColor
                .frame(width: width ?? 0)
            Color.black
                .opacity(0.2)
                .mask(LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .clear, location: 1)
                    ]),
                    startPoint: .leading, endPoint: .trailing
                ))
                .frame(width: 2)
        }
        .frame(height: barHeight - 0.5)
    }

    /// The stable container is what lets the fill fade out once the download is done, instead of being cut at
    /// whatever width it last had.
    var downloadOverlay: some View {
        ZStack(alignment: .leading) {
            if let downloadWidth {
                DownloadShimmer()
                    .mask(alignment: .leading) {
                        Color.black.frame(width: downloadWidth)
                    }
                    .transition(.opacity)
            }
        }
        .frame(height: max(0, barHeight - fillInset * 2))
        .animation(.easeOut(duration: Self.fillDuration), value: downloadWidth)
    }
}


/// A neutral fill with a highlight travelling across it.
private struct DownloadShimmer: View {
    @State private var travelled = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let highlight = max(width * 0.3, 30)
            Color.primary.opacity(0.3)
                .overlay(alignment: .leading) {
                    LinearGradient(
                        gradient: Gradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: Color.primary.opacity(0.35), location: 0.5),
                            .init(color: .clear, location: 1)
                        ]),
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: highlight)
                    .offset(x: travelled ? width : -highlight)
                }
                .clipped()
                .onAppear {
                    withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                        travelled = true
                    }
                }
        }
    }
}
