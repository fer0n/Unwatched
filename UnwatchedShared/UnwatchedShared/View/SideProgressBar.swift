//
//  SideProgressBar.swift
//  UnwatchedShared
//

import SwiftUI

/// The progress bar beside square podcast art: a full-height fill in the video bar's track,
/// its fill outlined like the thumbnail.
struct SideProgressBar: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()
    @Environment(\.pageThemeColor) var pageThemeColor

    let color: Color?
    let progress: Double?
    let download: Double?
    let height: CGFloat

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                #if os(visionOS)
                Color.primary.opacity(0.6)
                #else
                Color.clear.overlay(.thinMaterial)
                #endif
                // a stable container lets the download fill fade out once it's done
                ZStack(alignment: .leading) {
                    if let download {
                        DownloadShimmer()
                            .mask(alignment: .leading) {
                                Color.black.frame(width: width * download)
                            }
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: ProgressBar.fillDuration), value: download)
                if let progress {
                    (color ?? pageThemeColor ?? theme.color)
                        .frame(width: max(height, width * progress))
                        .clipShape(Capsule())
                        .overlay {
                            Capsule().strokeBorder(.secondary.opacity(0.25), lineWidth: 1)
                        }
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
    }
}
