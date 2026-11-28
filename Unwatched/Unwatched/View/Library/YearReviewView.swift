//
//  YearReviewView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ImageCacheManager.self) private var imageCacheManager
    @AppStorage(Const.themeColor) private var theme = ThemeColor()

    @State private var viewModel = YearReviewVM()
    @State private var index = 0
    @State private var isReplaying = false
    @State private var slideState = SlideProgress(slide: nil)
    @State private var replayCount = 0
    @State private var media = YearReviewMedia.all
    @State private var channelColors: [String: Color] = [:]
    @State private var raceWinner: RaceWinner?
    @State private var showShare = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let cards = viewModel.review?.cards ?? [.intro]
        let card = cards[min(index, cards.count - 1)]
        let duration = viewModel.review.map { card.duration(for: $0) } ?? 0
        let slide = slideID
        let current = slideProgress(for: slide)

        ZStack {
            Color.clear.overlay {
                ForEach(cards, id: \.self) { item in
                    let isActive = item == card && !isReplaying
                    YearReviewCardView(
                        card: item,
                        review: viewModel.review,
                        isLoading: viewModel.isLoading,
                        images: viewModel.images,
                        media: media,
                        isActive: isActive,
                        skipped: isActive && current.skipped,
                        outroBottomInset: Self.shareButtonHeight
                    )
                    .opacity(isActive ? 1 : 0)
                    .scaleEffect(isActive ? 1 : 0.92)
                    .accessibilityHidden(item != card)
                }
            }
            .padding(30)
            .frame(maxWidth: 500, maxHeight: .infinity)
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                tapZone(label: "previous") { step(-1, count: cards.count) }
                    .containerRelativeFrame(.horizontal) { width, _ in width / 3 }
                tapZone(label: "next") { skipOrAdvance(count: cards.count) }
            }
            .simultaneousGesture(swipe(count: cards.count))
        }
        .background {
            ZStack {
                background(
                    position: Double(min(index, cards.count - 1)),
                    card: card,
                    showsWinner: raceWinner?.slide == slide
                )
                YearReviewConfetti(isActive: card == .outro && !isReplaying, color: theme.color)
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            topBar(cards: cards, duration: duration, current: current)
        }
        .overlay(alignment: .bottom) {
            if card == .topChannels, viewModel.review?.hasBothMedia == true {
                YearReviewMediaPicker(media: $media, color: theme.color)
            } else if card == .outro, viewModel.review?.totalTime ?? 0 > 0 {
                shareButton
            }
        }
        .sheet(isPresented: $showShare) {
            if let review = viewModel.review {
                YearReviewShareSheet(review: review, images: viewModel.images, tints: shareTints(review))
                    .presentationDetents([.large])
                    .presentationBackground(Color(white: 0.09))
                    #if os(macOS)
                    .frame(width: 420, height: 640)
                #endif
            }
        }
        .sensoryFeedback(.selection, trigger: index)
        .sensoryFeedback(.impact(weight: .medium), trigger: current.skipped) { $1 }
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        #if os(iOS)
        .statusBarHidden()
        #endif
        .task {
            await viewModel.load()
        }
        .task(id: viewModel.review?.year) {
            await resolveChannelColors()
        }
        .onChange(of: viewModel.year) {
            index = 0
            media = .all
        }
        .task(id: slide) {
            slideState = SlideProgress(slide: slide)
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            slideState = slideProgress(for: slide).finished()
        }
        .task(id: WinnerTrigger(slide: slide, skipped: current.skipped)) {
            await showRaceWinner(card: card, slide: slide, skipped: current.skipped)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) {
            step(-1, count: cards.count)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            skipOrAdvance(count: cards.count)
            return .handled
        }
        .onAppear { isFocused = true }
    }

    /// Everything that restarts the slide's animation.
    private var slideID: SlideID {
        SlideID(
            index: index,
            media: media,
            year: viewModel.year,
            isLoading: viewModel.isLoading,
            replayCount: replayCount
        )
    }

    /// Fresh unless the stored state belongs to `slide`.
    private func slideProgress(for slide: SlideID) -> SlideProgress {
        slideState.slide == slide ? slideState : SlideProgress(slide: slide)
    }

    private func skipOrAdvance(count: Int) {
        let current = slideProgress(for: slideID)
        guard current.done || viewModel.isLoading else {
            slideState = current.finished(skipped: true)
            return
        }
        step(1, count: count)
    }

    private func step(_ offset: Int, count: Int) {
        guard !viewModel.isLoading else { return }
        let next = index + offset
        guard next >= 0, next < count else {
            if next >= count { dismiss() }
            return
        }
        withAnimation(.snappy(duration: 0.22)) {
            index = next
        }
    }

    /// Fades the slide out until its values have reset, then back in so its animations start over.
    /// On the last slide, starts the recap over instead.
    private func replay() {
        guard !isReplaying else { return }
        if let cards = viewModel.review?.cards, index >= cards.count - 1, index > 0 {
            withAnimation(.snappy(duration: 0.22)) { index = 0 }
            return
        }
        withAnimation(.snappy(duration: 0.22)) { isReplaying = true }
        Task {
            try? await Task.sleep(for: .seconds(YearReviewReset.fadeDuration + 0.1))
            withAnimation(.snappy(duration: 0.22)) { isReplaying = false }
            replayCount += 1
        }
    }

    private func tapZone(label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture(perform: action)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }

    private func topBar(cards: [YearReviewCard], duration: Double, current: SlideProgress) -> some View {
        VStack(spacing: 12) {
            TimelineView(.animation(paused: current.done || isReplaying)) { timeline in
                let elapsed = timeline.date.timeIntervalSince(current.start)
                let progress = current.done || duration <= 0 ? 1 : min(1, elapsed / duration)
                HStack(spacing: 4) {
                    ForEach(cards.indices, id: \.self) { cardIndex in
                        Capsule()
                            .fill(.white.opacity(0.3))
                            .frame(height: 3)
                            .overlay(alignment: .leading) {
                                GeometryReader { geometry in
                                    Capsule()
                                        .fill(.white.opacity(0.9))
                                        .frame(width: geometry.size.width * fill(cardIndex, progress: progress))
                                }
                            }
                    }
                }
            }
            HStack {
                if viewModel.availableYears.count > 1 {
                    Picker("yearReview", selection: $viewModel.year) {
                        ForEach(viewModel.availableYears, id: \.self) { year in
                            Text(verbatim: String(year)).tag(year)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                Spacer()
                barButton(systemName: Const.clearNoFillSF, label: "close") { dismiss() }
            }
            .overlay {
                barButton(systemName: "arrow.counterclockwise", label: "yearReviewReplay", action: replay)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    /// Down closes the recap, left and right change slides.
    private func swipe(count: Int) -> some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                let width = value.predictedEndTranslation.width
                let height = value.predictedEndTranslation.height
                if abs(width) > abs(height) {
                    guard abs(width) > 80 else { return }
                    step(width < 0 ? 1 : -1, count: count)
                } else if height > 120 {
                    dismiss()
                }
            }
    }

    private func fill(_ cardIndex: Int, progress: Double) -> Double {
        if cardIndex < index { return 1 }
        return cardIndex == index ? progress : 0
    }

    private func background(position: Double, card: YearReviewCard, showsWinner: Bool) -> some View {
        YearReviewBackground.gradient(theme.color, position: position)
            .overlay {
                let color = raceWinner.flatMap { channelColors[$0.channelId] } ?? theme.color
                YearReviewBackground.gradient(color, position: position)
                    .opacity(showsWinner ? 1 : 0)
                    .animation(.easeInOut(duration: 0.6), value: showsWinner)
            }
            .animation(.easeInOut(duration: 0.3), value: card)
    }

}

// MARK: - Buttons & channel colors

extension YearReviewView {
    private func barButton(
        systemName: String,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.subheadline.weight(.semibold))
                .opacity(0.6)
                .padding(8)
                .contentShape(.rect)
        }
        .accessibilityLabel(label)
        .buttonStyle(.plain)
    }

    private static let shareButtonHeight: CGFloat = 64

    private var shareButton: some View {
        Button {
            showShare = true
        } label: {
            Label("yearReviewShare", systemImage: "square.and.arrow.up")
                .font(.headline)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .padding(.bottom, 12)
    }

    /// Tints the background once the channel race settles, right away when skipped.
    private func showRaceWinner(card: YearReviewCard, slide: SlideID, skipped: Bool) async {
        guard card == .topChannels, let review = viewModel.review,
              let winner = review.channelRace[media]?.winner else { return }
        if !skipped {
            try? await Task.sleep(for: .seconds(RaceTiming.settled(stepCount: review.raceStepMonths.count)))
            guard !Task.isCancelled else { return }
        }
        raceWinner = RaceWinner(slide: slide, channelId: winner.id)
    }

    /// The theme color, then each top channel's (and race winner's) color once.
    private func shareTints(_ review: YearReview) -> [YearReviewShareTint] {
        var tints = [YearReviewShareTint(id: "theme", color: theme.color, channelId: nil)]
        var seen: Set<String> = [Self.hex(theme.color)]
        for channelId in colorChannelIds(review) {
            guard let color = channelColors[channelId], seen.insert(Self.hex(color)).inserted else { continue }
            tints.append(YearReviewShareTint(id: channelId, color: color, channelId: channelId))
        }
        return tints
    }

    private static func hex(_ color: Color) -> String {
        PageColorChoice(color: color).rawValue ?? ""
    }

    private func colorChannelIds(_ review: YearReview) -> [String] {
        var ids = review.topChannels.map(\.channelId)
        for media in YearReviewMedia.allCases {
            if let id = review.channelRace[media]?.winner?.id, !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// The channels' page colors, as their own pages show them in dark mode.
    private func resolveChannelColors() async {
        guard let review = viewModel.review else { return }
        let resolver = PageColorResolver(imageCacheManager: imageCacheManager, colorScheme: .dark)
        var colors = channelColors
        for channelId in colorChannelIds(review) where colors[channelId] == nil {
            guard let image = viewModel.images[channelId] else { continue }
            if let chosen = resolver.color(for: image.tint) {
                colors[channelId] = chosen
            } else if let url = image.thumbnailUrl {
                if let cached = resolver.cachedColor(imageUrl: url) {
                    colors[channelId] = cached
                } else {
                    colors[channelId] = await resolver.resolve(imageUrl: url)
                    guard !Task.isCancelled else { return }
                }
            }
        }
        channelColors = colors
    }
}

private struct RaceWinner {
    let slide: SlideID
    let channelId: String
}

private struct WinnerTrigger: Hashable {
    let slide: SlideID
    let skipped: Bool
}

private struct SlideID: Hashable {
    let index: Int
    let media: YearReviewMedia
    let year: Int
    let isLoading: Bool
    let replayCount: Int
}

private struct SlideProgress {
    let slide: SlideID?
    var start = Date.now
    var done = false
    var skipped = false

    func finished(skipped: Bool = false) -> SlideProgress {
        var copy = self
        copy.done = true
        copy.skipped = copy.skipped || skipped
        return copy
    }
}

#Preview {
    YearReviewView()
        .previewEnvironments()
}
