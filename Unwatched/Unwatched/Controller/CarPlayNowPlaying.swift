//
//  CarPlayNowPlaying.swift
//  Unwatched
//

#if os(iOS)
import CarPlay
import SwiftData
import UnwatchedShared

@MainActor
final class CarPlayNowPlaying: NSObject {
    private weak var interfaceController: CPInterfaceController?
    private weak var speedTemplate: CPListTemplate?
    private weak var chapterTemplate: CPListTemplate?
    private var isInstalled = false
    private var shownButtons: Buttons?

    private struct Buttons: Equatable {
        let hasPrevious: Bool
        let hasNext: Bool
        let speed: Double
        let hasVideo: Bool
        let hasChapters: Bool
        let currentChapterId: String?
    }

    init(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
    }

    func install() {
        isInstalled = true
        CPNowPlayingTemplate.shared.add(self)
        NowPlayingCenter.shared.isCarPlayActive = true
        BackgroundPlaybackManager.shared.prepare()
        updateButtons()
    }

    func uninstall() {
        isInstalled = false
        shownButtons = nil
        CPNowPlayingTemplate.shared.remove(self)
        CPNowPlayingTemplate.shared.isAlbumArtistButtonEnabled = false
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([])
        NowPlayingCenter.shared.isCarPlayActive = false
    }

    private func updateButtons() {
        guard isInstalled else {
            return
        }
        let buttons = withObservationTracking {
            let player = PlayerManager.shared
            return Buttons(
                hasPrevious: player.currentChapter != nil,
                hasNext: player.nextChapter != nil,
                speed: player.playbackSpeed,
                hasVideo: player.video != nil,
                hasChapters: player.video?.orderedChapterData.isEmpty == false,
                currentChapterId: player.currentChapter?.chapterId
            )
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateButtons() }
        }
        guard buttons != shownButtons else {
            return
        }
        if buttons.currentChapterId != shownButtons?.currentChapterId {
            refreshChapters()
        }
        shownButtons = buttons
        CPNowPlayingTemplate.shared.isAlbumArtistButtonEnabled = buttons.hasChapters

        let previousChapter = Self.button(Const.previousChapterSF) {
            Log.info("carPlay: previous chapter")
            _ = PlayerManager.shared.goToPreviousChapter()
        }
        previousChapter.isEnabled = buttons.hasPrevious
        let nextChapter = Self.button(Const.nextChapterSF) {
            Log.info("carPlay: next chapter")
            _ = PlayerManager.shared.goToNextChapter()
        }
        nextChapter.isEnabled = buttons.hasNext
        let speed = CPNowPlayingImageButton(image: speedImage(buttons.speed)) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showSpeeds()
            }
        }
        let nextVideo = Self.button(Const.nextVideoSF) {
            Log.info("carPlay: next video")
            PlayerManager.shared.markVideoWatched(showMenu: false, source: .userInteraction)
        }
        let more = Self.button("ellipsis") { [weak self] in
            self?.showMore()
        }
        more.isEnabled = buttons.hasVideo
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([previousChapter, nextChapter, speed, more, nextVideo])
    }

    private static func button(_ symbol: String, action: @escaping @MainActor () -> Void) -> CPNowPlayingImageButton {
        CPNowPlayingImageButton(image: UIImage(systemName: symbol) ?? UIImage()) { _ in
            MainActor.assumeIsolated(action)
        }
    }

    // MARK: More

    private func showMore() {
        guard let video = PlayerManager.shared.video else {
            return
        }
        let id = video.persistentModelID
        let isBookmarked = video.bookmarkedDate != nil
        let markWatched = moreItem("markWatched", symbol: "checkmark", for: id) { [weak self] in
            Log.info("carPlay: mark watched")
            PlayerManager.shared.markVideoWatched(showMenu: false, source: .nextUp)
            self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
        }
        let clear = moreItem("clearVideo", symbol: Const.clearNoFillSF, for: id) { [weak self] in
            Log.info("carPlay: clear video")
            PlayerManager.shared.clearVideo(DataProvider.mainContext)
            self?.interfaceController?.popTemplate(animated: true, completion: nil)
        }
        let bookmarkKey: String.LocalizationValue = isBookmarked ? "bookmarked" : "addBookmark"
        let bookmarkSymbol = isBookmarked ? "bookmark.fill" : "bookmark"
        let bookmark = moreItem(bookmarkKey, symbol: bookmarkSymbol, for: id) { [weak self] in
            Log.info("carPlay: bookmark \(!isBookmarked)")
            _ = VideoService.toggleBookmarkFetch(id, DataProvider.mainContext)
            self?.interfaceController?.popTemplate(animated: true, completion: nil)
        }
        let template = CPListTemplate(
            title: String(localized: "moreOptions"),
            sections: [CPListSection(items: [markWatched, clear, bookmark])]
        )
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private func moreItem(
        _ text: String.LocalizationValue,
        symbol: String,
        for id: PersistentIdentifier,
        action: @escaping @MainActor () -> Void
    ) -> CPListItem {
        CPListItem.option(String(localized: text), symbol: symbol, checked: false) { [weak self] in
            guard PlayerManager.shared.video?.persistentModelID == id else {
                self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                return
            }
            action()
        }
    }

    // MARK: Chapters

    private func showChapters() {
        guard let sections = chapterSections() else {
            return
        }
        Log.info("carPlay: chapters")
        let template = CPListTemplate(title: String(localized: "chapters"), sections: sections)
        chapterTemplate = template
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private func chapterSections() -> [CPListSection]? {
        let player = PlayerManager.shared
        guard let video = player.video else {
            return nil
        }
        let chapters = video.orderedChapterData
        guard !chapters.isEmpty else {
            return nil
        }
        let id = video.persistentModelID
        let currentId = player.currentChapter?.chapterId
        let items = chapters.map { chapter in
            let isCurrent = chapter.chapterId == currentId
            let time = ChapterListItem.ChapterTimeInfo(
                chapter: chapter,
                currentTime: isCurrent ? player.currentTime : nil
            ).short
            let item = CPListItem(
                text: chapter.titleText ?? time,
                detailText: chapter.titleText == nil ? nil : time,
                image: UIImage(systemName: chapter.isActive ? "checkmark.circle.fill" : "circle"),
                accessoryImage: nil,
                accessoryType: .none
            )
            item.isPlaying = isCurrent
            item.playingIndicatorLocation = .trailing
            item.handler = { [weak self] _, completion in
                MainActor.assumeIsolated {
                    defer { completion() }
                    self?.selectChapter(chapter.chapterId, of: id)
                }
            }
            return item
        }
        return [CPListSection(items: Array(items.prefix(CPListTemplate.maximumItemCount)))]
    }

    private func refreshChapters() {
        if let chapterTemplate, let sections = chapterSections() {
            chapterTemplate.updateSections(sections)
        }
    }

    private func selectChapter(_ chapterId: String, of id: PersistentIdentifier) {
        let player = PlayerManager.shared
        guard let video = player.video, video.persistentModelID == id,
              let chapter = video.orderedChapterData.first(where: { $0.chapterId == chapterId }) else {
            interfaceController?.popToRootTemplate(animated: true, completion: nil)
            return
        }
        if !chapter.isActive {
            Log.info("carPlay: enable chapter")
            player.setChapterActive(true, chapter, of: video)
            refreshChapters()
            return
        }
        Log.info("carPlay: chapter")
        player.playChapter(chapter, of: video, source: "carPlay", modelContext: DataProvider.mainContext)
        interfaceController?.popTemplate(animated: true, completion: nil)
    }

    // MARK: Speed

    // the system's rate button reads the paused rate, 0; CarPlay fits the image to the button's width
    private func speedImage(_ speed: Double) -> UIImage {
        let font = UIFont.systemFont(ofSize: 40, weight: .semibold, width: .compressed)
        let text = NSMutableAttributedString(string: SpeedHelper.formatSpeed(speed), attributes: [.font: font])
        text.append(NSAttributedString(string: "×", attributes: [.font: font.withSize(28)]))
        let size = CGSize(width: ceil(text.size().width), height: ceil(font.capHeight))
        let format = UIGraphicsImageRendererFormat()
        format.scale = interfaceController?.carTraitCollection.displayScale ?? 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            text.draw(at: CGPoint(x: 0, y: size.height - font.ascender))
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private func showSpeeds() {
        let template = CPListTemplate(title: String(localized: "playbackSpeed"), sections: speedSections())
        speedTemplate = template
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    // quick speeds first: a list can't open scrolled to the current speed
    private func speedSections() -> [CPListSection] {
        let current = PlayerManager.shared.playbackSpeed
        let recent = CloudStorageSync.shared.string(for: Const.recentPlaybackSpeeds) ?? ""
        let quick = RecentSpeeds.menuSpeeds(recent).map { speedItem($0, current: current) }
        let all = SpeedHelper.remoteSelectable.map { speedItem($0, current: current) }
        let trimSilence = trimSilenceItem().map { [CPListSection(items: [$0])] } ?? []
        return trimSilence + [CPListSection(items: quick), CPListSection(items: all)]
    }

    private func speedItem(_ speed: Double, current: Double) -> CPListItem {
        CPListItem.option(SpeedHelper.label(speed), checked: SpeedHelper.isSame(speed, current)) { [weak self] in
            Log.info("carPlay: speed \(speed)")
            PlayerManager.shared.playbackSpeed = speed
            self?.interfaceController?.popTemplate(animated: true, completion: nil)
        }
    }

    private func trimSilenceItem() -> CPListItem? {
        guard !hidesPremiumEntries else {
            return nil
        }
        let isOn = UserDefaults.standard.bool(forKey: Const.trimSilence)
        let item = CPListItem.option(
            String(localized: "trimSilence"),
            symbol: isOn ? Const.trimSilenceSF : Const.trimSilenceOffSF,
            checked: isOn
        ) { [weak self] in
            Log.info("carPlay: trim silence \(!isOn)")
            PlayerManager.shared.setTrimSilence(!isOn)
            if let self {
                self.speedTemplate?.updateSections(self.speedSections())
            }
        }
        item.isEnabled = PlayerManager.shared.video?.isPodcast == true && (isOn || CloudKeyValueStore.hasPremium)
        return item
    }
}

extension CarPlayNowPlaying: @MainActor CPNowPlayingTemplateObserver {
    func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        showChapters()
    }
}

extension CPListItem {
    @MainActor
    static func option(
        _ text: String,
        symbol: String? = nil,
        checked: Bool,
        action: @escaping @MainActor () -> Void
    ) -> CPListItem {
        let item = CPListItem(
            text: text,
            detailText: nil,
            image: symbol.flatMap { UIImage(systemName: $0) },
            accessoryImage: checked ? UIImage(systemName: "checkmark") : nil,
            accessoryType: .none
        )
        item.handler = { _, completion in
            MainActor.assumeIsolated {
                action()
                completion()
            }
        }
        return item
    }
}
#endif
