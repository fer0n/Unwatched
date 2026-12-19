//
//  PlayerMoreMenuButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
import SwiftData

struct PlayerMoreMenuButton<Content>: View where Content: View {
    @Environment(PlayerManager.self) var player
    @Environment(ImageCacheManager.self) var imageCacheManager
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.originalColorScheme) var originalColorScheme
    @State var channelColor: Color?
    @State var hapticToggle = false
    @State var flashSymbol: String?
    @State var shareRequest: IdentifiableURL?

    @State var sleepTimerVM: SleepTimerViewModel

    var showClear = false
    var showWatched = false
    var isCircleVariant = false
    let contentImage: ((Image) -> Content)

    var body: some View {
        Menu {
            // its own view so the entries are only built when the menu is opened: the player
            // controls construct this button often enough that building them eagerly costs frames
            PlayerMoreMenuContent(
                hapticToggle: $hapticToggle,
                flashSymbol: $flashSymbol,
                shareRequest: $shareRequest,
                sleepTimerVM: $sleepTimerVM,
                channelColor: channelColor,
                showClear: showClear,
                showWatched: showWatched,
                isCircleVariant: isCircleVariant
            )
        } label: {
            self.contentImage(icon)
                .contentTransition(transition)
                .task(id: flashSymbol) {
                    if flashSymbol != nil {
                        try? await Task.sleep(s: 1)
                        withAnimation {
                            flashSymbol = nil
                        }
                    }
                }
        }
        #if !os(visionOS)
        .buttonStyle(.plain)
        #endif
        #if os(iOS)
        .background(ShareSheetPresenter(request: shareRequest))
        #endif
        .menuIndicator(.hidden)
        .environment(\.menuOrder, .fixed)
        .task(id: "\(player.video?.youtubeId ?? "")-\(menuColorScheme)") {
            channelColor = await resolveChannelColor()
        }
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
        .help("moreOptions")
        .accessibilityLabel(String(localized: "moreOptions"))
        .accessibilityValue(sleepTimerVM.remainingText.map { String(localized: "sleepTimer\($0)") } ?? "")
    }

    // the player forces dark, but menus follow the app's appearance
    var menuColorScheme: ColorScheme {
        originalColorScheme ?? colorScheme
    }

    func resolveChannelColor() async -> Color? {
        guard let video = player.video else { return nil }
        let resolver = PageColorResolver(imageCacheManager: imageCacheManager, colorScheme: menuColorScheme)
        if let chosen = resolver.color(for: video.channelColorChoice) {
            return resolver.iconColor(for: chosen)
        }
        guard let imageUrl = video.channelColorImageUrl else { return nil }
        return resolver.iconColor(for: await resolver.resolve(imageUrl: imageUrl))
    }

    var transition: ContentTransition {
        ContentTransition.symbolEffect(.replace.magic(fallback: .replace))
    }

    var icon: Image {
        let minutes = sleepTimerVM.remainingMinutes
        if flashSymbol == nil, !isCircleVariant, minutes > 0, minutes < 100 {
            return Self.numberImage(minutes)
        }
        return Image(systemName: systemName)
    }

    /// The remaining minutes drawn as a template image, so callers style it like a symbol.
    static func numberImage(_ number: Int) -> Image {
        let size = CGSize(width: 30, height: 24)
        return Image(size: size) { context in
            // the speed control's font
            let text = Text(verbatim: "\(number)")
                .font(.system(size: 18))
                .fontWidth(.standard)
                .fontWeight(.bold)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
        }
        .renderingMode(.template)
    }

    var systemName: String {
        if let flashSymbol {
            return flashSymbol
        } else if sleepTimerVM.isOn {
            // number symbols only go up to 50
            let minutes = sleepTimerVM.remainingMinutes
            if isCircleVariant && minutes > 0 && minutes <= 50 {
                return "\(minutes).circle.fill"
            }
            return isCircleVariant
                ? "moon.circle.fill"
                : "moon.zzz.fill"
        } else {
            return isCircleVariant
                ? "ellipsis.circle.fill"
                : "ellipsis"
        }
    }
}

/// Entries of the player's more menu, kept apart from the button so they're only built on demand.
struct PlayerMoreMenuContent: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()
    @AppStorage(Const.surroundingEffect) var surroundingEffect = true
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .youtubeEmbedded
    @AppStorage(Const.browserDisplayMode) var browserDisplayMode: BrowserDisplayMode = .inApp
    @AppStorage(Const.preferPlayerType) var preferPlayerType: Bool = false

    @Environment(\.modelContext) var modelContext
    @Environment(NavigationManager.self) var navManager
    @Environment(PlayerManager.self) var player

    @Binding var hapticToggle: Bool
    @Binding var flashSymbol: String?
    @Binding var shareRequest: IdentifiableURL?
    @Binding var sleepTimerVM: SleepTimerViewModel
    var channelColor: Color?

    var showClear = false
    var showWatched = false
    var isCircleVariant = false

    var body: some View {
        Group {
            playbackSection
            Divider()

            if showClear || showWatched {
                ExtendedPlayerActions(
                    showClear: showClear,
                    showWatched: showWatched
                )
                Divider()
            }

            bookmarkButton
            if let video = player.video, !video.isPodcast {
                youtubeLikeButton(video.youtubeId)
            }
            deferDateButton
            Divider()

            linksSection
        }
        #if !os(macOS)
        .tint(channelColor ?? theme.color)
        #endif
    }

    @ViewBuilder var playbackSection: some View {
        #if !os(visionOS)
        SleepTimer(viewModel: $sleepTimerVM)
        #endif
        if player.showsCaptionControls {
            if let captions = player.captionLanguages, captions.tracks.count > 1 {
                captionLanguageMenu(captions)
            } else {
                captionsToggle
            }
        }
        if playerType.playsNatively && player.availableAudioLanguages.count > 1 {
            Menu {
                ForEach(player.availableAudioLanguages, id: \.code) { lang in
                    Button {
                        player.setAudioLanguage(lang.code)
                        Signal.interaction("Player.MoreMenu", "audioLanguage")
                    } label: {
                        if lang.code == player.selectedAudioLanguage {
                            Label(lang.name, systemImage: "checkmark")
                        } else {
                            Text(lang.name)
                        }
                    }
                }
            } label: {
                Label("audioLanguage", systemImage: "globe")
            }
        }
        if (playerType == .native || player.plays3D) && player.availableVideoQualities.count > 1 {
            Menu {
                ForEach(player.availableVideoQualities, id: \.height) { quality in
                    Button {
                        player.setVideoQuality(quality.height)
                        Signal.interaction("Player.MoreMenu", "videoQuality")
                    } label: {
                        if quality.height == player.selectedVideoQuality {
                            Label(quality.label, systemImage: "checkmark")
                        } else {
                            Text(quality.label)
                        }
                    }
                }
            } label: {
                Label("videoQuality", systemImage: "film.fill")
            }
        }
        // a podcast episode plays natively whatever the setting says
        if player.video?.isPodcast == true {
            if player.offersPodcastVideo && !preferPlayerType {
                podcastVideoToggle
            }
        } else if !preferPlayerType {
            Menu {
                PlayerTypeMenuContent()
            } label: {
                Label("playerType", systemImage: playerType.systemImage)
            }
        }
        #if os(iOS)
        if preferPlayerType {
            airPlayButton
            airPlayHDToggle
        }
        #endif
        ReloadPlayerButton()
    }

    @ViewBuilder var linksSection: some View {
        if browserDisplayMode != .disabled, let url = player.video?.url {
            Button {
                navManager.showMenu = true
                openUrl(url)
                Signal.interaction("Player.MoreMenu", "openInBrowser")
            } label: {
                Text("openInAppBrowser")
                Image(systemName: Const.viewInBrowserSF)
                    .padding(5)
            }
        }
        if let video = player.video {
            CopyUrlOptions(
                video: video,
                getTimestamp: getTimestamp,
                share: share
            ) {
                hapticToggle.toggle()
                flashSymbol = isCircleVariant ? "checkmark.circle.fill" : "checkmark"
            }
        }

        #if os(visionOS)
        CheckmarkToggle("surroundingEffect", systemImage: "circle.lefthalf.filled", isOn: $surroundingEffect)
        #endif
    }

    #if os(iOS)
    var airPlayButton: some View {
        Button {
            AirPlayPicker.present()
            hapticToggle.toggle()
        } label: {
            Label("airPlay", systemImage: "airplay.audio")
        }
    }

    var airPlayHDToggle: some View {
        CheckmarkToggle("airplayHD", systemImage: "airplay.video", isOn: Binding(
            get: { player.airplayHD && player.airplayHDApplies },
            set: { player.setAirplayHD($0) }
        ))
        .disabled(!player.airplayHDApplies)
    }
    #endif

    var podcastVideoToggle: some View {
        CheckmarkToggle("playPodcastVideo", systemImage: "film", isOn: player.playsPodcastVideo) {
            player.togglePodcastVideo()
            hapticToggle.toggle()
            Signal.interaction("Player.MoreMenu", "podcastVideo")
        }
    }

    var captionsToggle: some View {
        CheckmarkToggle("captions", systemImage: "captions.bubble", isOn: player.captionsOn) {
            player.toggleCaptions()
            hapticToggle.toggle()
            Signal.interaction("Player.MoreMenu", "captions")
        }
    }

    private static let captionsOffTag = ""

    func shownCaptionLanguage(_ tracks: [CaptionOption]) -> String {
        guard let selected = player.captions?.selected else { return Self.captionsOffTag }
        return tracks.contains { $0.code == selected } ? selected : tracks.first?.code ?? Self.captionsOffTag
    }

    func captionLanguageMenu(_ captions: CaptionReport) -> some View {
        let shown = shownCaptionLanguage(captions.tracks)
        let groups = captions.grouped(shown: shown)
        return Menu {
            Section {
                captionChoice(Self.captionsOffTag, shown: shown, label: Text("off"))
            }
            Section {
                captionChoices(groups.relevant, shown: shown)
                if !groups.more.isEmpty {
                    Menu("moreLanguages") {
                        captionChoices(groups.more, shown: shown)
                    }
                }
            }
        } label: {
            Label("captions", systemImage: player.captionsOn ? "captions.bubble.fill" : "captions.bubble")
        }
    }

    func captionChoices(_ tracks: [CaptionOption], shown: String) -> some View {
        ForEach(tracks, id: \.code) { track in
            captionChoice(track.code, shown: shown, label: Text(verbatim: track.name))
        }
    }

    func captionChoice(_ code: String, shown: String, label: Text) -> some View {
        Toggle(isOn: Binding(
            get: { shown == code },
            set: { _ in
                player.setCaptions(code)
                hapticToggle.toggle()
                Signal.interaction("Player.MoreMenu", "captionLanguage")
            }
        )) {
            label
        }
    }

    var deferDateButton: some View {
        Button {
            navManager.showMenu = false
            navManager.showDeferDateSelector = true
            Signal.interaction("Player.MoreMenu", "defer")
        } label: {
            if let deferDate = player.video?.deferDate {
                Text("deferredUntil \(deferDate.formatted(.dateTime.day().month(.abbreviated)))")
                Image(systemName: "clock.fill")
            } else {
                Text("deferVideo")
                Image(systemName: "clock")
            }
        }
    }

    var bookmarkButton: some View {
        Button(action: toggleBookmark) {
            let isBookmarked = player.video?.bookmarkedDate != nil
            Text(isBookmarked ? "bookmarked" : "addBookmark")
            Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
        }
    }

    func youtubeLikeButton(_ youtubeId: String) -> some View {
        let likes = YoutubeLikeManager.shared
        let isLiked = likes.isLiked(youtubeId)
        return Button {
            toggleYoutubeLike(youtubeId, like: !isLiked)
        } label: {
            Text(isLiked ? "liked" : "like")
            Image(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
        }
        .disabled(likes.isPending(youtubeId))
    }

    func toggleYoutubeLike(_ youtubeId: String, like: Bool) {
        Signal.interaction("Player.MoreMenu", like ? "youtubeLike" : "youtubeRemoveLike")
        Task {
            guard await BrowserManager.shared.isLoggedIntoYoutube() else {
                openYoutubeLogin()
                return
            }
            flashSymbol = switch (like, isCircleVariant) {
            case (true, true): "hand.thumbsup.circle.fill"
            case (true, false): "hand.thumbsup.fill"
            case (false, true): "hand.thumbsup.circle"
            case (false, false): "hand.thumbsup"
            }
            hapticToggle.toggle()
            do {
                try await YoutubeLikeManager.shared.setLiked(like, youtubeId: youtubeId)
                BrowserManager.shared.reloadIfShowing(youtubeId: youtubeId)
            } catch HomeFeedService.HomeFeedError.signedOut {
                flashSymbol = nil
                openYoutubeLogin()
            } catch {
                Log.error("youtube like failed: \(error)")
                Signal.error("youtubeLikeFailed")
                flashSymbol = isCircleVariant ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill"
                hapticToggle.toggle()
            }
        }
    }

    func openYoutubeLogin() {
        navManager.showMenu = true
        navManager.openUrlInApp(.url(UrlService.youtubeLoginUrl.absoluteString))
    }

    func openUrl(_ url: URL) {
        navManager.openUrlInApp(.url(url.absoluteString))
        hapticToggle.toggle()
    }

    func toggleBookmark() {
        if let video = player.video {
            if video.bookmarkedDate != nil {
                flashSymbol = isCircleVariant
                    ? "bookmark.circle.fill"
                    : "bookmark.slash.fill"
            } else {
                flashSymbol = isCircleVariant
                    ? "bookmark.circle.fill"
                    : "bookmark.fill"
            }

            VideoService.toggleBookmark(video)
            hapticToggle.toggle()
            Signal.interaction("Player.MoreMenu", "bookmark")
        }
    }

    var share: ((URL) -> Void)? {
        #if os(iOS)
        { shareRequest = IdentifiableURL(url: $0) }
        #else
        nil
        #endif
    }

    func getTimestamp() -> Double {
        player.currentTime ?? player.video?.elapsedSeconds ?? 0
    }
}

#Preview {
    PlayerMoreMenuButton(
        sleepTimerVM: SleepTimerViewModel()) { image in
        image
    }
    .environment(PlayerManager.getDummy())
    .environment(NavigationManager())
    .environment(ImageCacheManager())
}
