//
//  MyTint.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct MyTint: ViewModifier {
    @AppStorage(Const.themeColor) var theme: ThemeColor = .defaultTheme
    @Environment(\.pageThemeColor) var pageThemeColor

    func body(content: Content) -> some View {
        content
            .tint(pageThemeColor ?? theme.color)
    }
}

private struct MyForegroundTint: ViewModifier {
    @AppStorage(Const.themeColor) var theme: ThemeColor = .defaultTheme
    @Environment(\.pageForegroundColor) var pageForegroundColor

    func body(content: Content) -> some View {
        content
            .tint(pageForegroundColor ?? theme.color)
    }
}

/// Colors a page with its channel: the tint, progress bars, status badges, chips and swipe actions.
private struct ChannelPageColor: ViewModifier {
    @Environment(ImageCacheManager.self) var imageCacheManager
    @Environment(\.colorScheme) var colorScheme
    @State var pageColor: Color?

    /// nil: no channel color, e.g. on Watch Later
    let imageUrl: URL?
    let choice: PageColorChoice

    func body(content: Content) -> some View {
        content
            .tint(pageColor)
            .environment(\.pageThemeColor, pageColor)
            .environment(\.swipeActionColor, pageColor?.darkenedForSwipeActions)
            .environment(\.pageForegroundColor, resolver.iconColor(for: pageColor))
            .task(id: PageColorKey(imageUrl: imageUrl, choice: choice, colorScheme: colorScheme)) {
                await resolvePageColor()
            }
            #if os(visionOS)
            .tint(nil)
        #endif
    }

    private var resolver: PageColorResolver {
        PageColorResolver(imageCacheManager: imageCacheManager, colorScheme: colorScheme)
    }

    private func resolvePageColor() async {
        guard let imageUrl else {
            pageColor = nil
            return
        }
        if let chosen = resolver.color(for: choice) {
            pageColor = chosen
            return
        }
        // no flash of the old or theme color when it's already known
        pageColor = resolver.cachedColor(imageUrl: imageUrl)
        let color = await resolver.resolve(imageUrl: imageUrl)
        guard !Task.isCancelled else { return }
        pageColor = color
    }
}

private struct PageColorKey: Equatable {
    let imageUrl: URL?
    let choice: PageColorChoice
    let colorScheme: ColorScheme
}

extension Video {
    /// The channel avatar or podcast cover, else the video's own thumbnail.
    var channelColorImageUrl: URL? {
        subscription?.thumbnailUrl ?? thumbnailUrl
    }

    var channelColorChoice: PageColorChoice {
        subscription?.tint ?? .automatic
    }
}

extension View {
    func channelPageColor(imageUrl: URL?, choice: PageColorChoice = .automatic) -> some View {
        modifier(ChannelPageColor(imageUrl: imageUrl, choice: choice))
    }

    func myTint(neutral: Bool = false) -> some View {
        self.apply {
            if neutral && Device.isVision {
                $0.tint(nil)
            } else {
                $0.modifier(MyTint())
            }
        }
    }

    func myForegroundTint() -> some View {
        modifier(MyForegroundTint())
    }

    func visionForegroundColor() -> some View {
        self
            #if os(visionOS)
            .tint(.primary)
            .foregroundStyle(.primary)
        #endif
    }
}
