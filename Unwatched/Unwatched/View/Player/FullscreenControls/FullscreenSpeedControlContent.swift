//
//  FullscreenSpeedControlContent.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

extension FullscreenSpeedControlContent {
    struct Values {
        #if os(visionOS)
        static let height: CGFloat = 15
        #else
        static let height: CGFloat = 10
        #endif

        static let padding: CGFloat = 20
        static let frameHeight: CGFloat = padding * 2 + height
    }
}

struct FullscreenSpeedControlContent: View {
    let value: Double
    let onChange: (Double) -> Void
    let triggerInteraction: () -> Void
    @Binding var isInteracting: Bool

    var fontSize: CGFloat = 18
    var fontWidth: Font.Width = .compressed
    /// Width the control occupies; the scroll area itself stays wider so wide speeds aren't cut off.
    var frameWidth: CGFloat = 30

    @State var viewModel = ViewModel()
    @Environment(PlayerManager.self) var player

    var body: some View {
        ScrollView {
            VStack(spacing: 11) {
                ForEach(
                    ViewModel.formattedSpeedsEnumerated,
                    id: \.offset
                ) { index, speed in
                    Text(verbatim: speed)
                        .fixedSize()
                        .id(index)
                }
                .font(.system(size: fontSize))
                .frame(height: Values.height)
                .fontWidth(fontWidth)
                .fontWeight(.bold)
            }
            .scrollTargetLayout()
        }
        .opacity(viewModel.currentPage == nil ? 0 : 1)
        .onScrollPhaseChange { oldPhase, newPhase in
            let outcome = viewModel.handleScrollPhaseChange(from: oldPhase, to: newPhase)
            if let isActive = outcome.interactionActive {
                isInteracting = isActive
            }
            if outcome.shouldCommit {
                triggerChange(viewModel.currentPage)
            } else if outcome.interactionActive == false {
                // An interrupted programmatic animation can settle off the live speed;
                // snap the wheel back without writing the stale page to the player.
                viewModel.setCurrentPage(value)
            }
        }
        .sensoryFeedback(Const.sensoryFeedback, trigger: viewModel.currentPage) { old, _ in
            old != nil && (viewModel.isUserScrolling || viewModel.isTemporarySpeedChange)
        }
        .scrollTargetBehavior(.viewAligned)
        .safeAreaPadding(.vertical, Values.padding)
        .scrollPosition(id: $viewModel.currentPage, anchor: .center)
        .scrollIndicators(.never)
        .mask(viewModel.mask)
        .frame(width: frameWidth + 20, height: Values.frameHeight)
        .frame(width: viewModel.isScrolling ? nil : 22, height: viewModel.isScrolling ? nil : 22)
        .frame(width: frameWidth, height: 30)
        #if os(macOS)
        // the scroll view moves too far per wheel detent, so it's stepped manually instead
        .overlay {
            ScrollWheelStepper(onStep: handleStep)
        }
        #endif
        .onChange(of: viewModel.currentPage) { old, _ in
            guard let currentPage = viewModel.currentPage, old != nil else {
                return
            }
            triggerInteraction()
            viewModel.task?.cancel()
            guard viewModel.pendingUserChange else {
                return
            }
            viewModel.task = Task {
                do {
                    try await Task.sleep(for: .milliseconds(700))
                    guard viewModel.consumePendingUserChangeForDebounce() else {
                        return
                    }
                    triggerChange(currentPage)
                } catch { }
            }
        }
        .onChange(of: value) {
            viewModel.prepareForExternalValueChange(temporarySpeed: player.temporaryPlaybackSpeed)
            withAnimation {
                viewModel.setCurrentPage(value)
            }
        }
        .task {
            viewModel.handleAppear(value)
        }
    }

    #if os(macOS)
    /// Moves the selection by one speed, taking over what the scroll view's own scrolling does elsewhere.
    func handleStep(_ direction: Int) {
        guard let currentPage = viewModel.currentPage else {
            return
        }
        let next = currentPage + direction
        guard ViewModel.speeds.indices.contains(next) else {
            return
        }

        viewModel.handleScrolling(true)
        viewModel.isUserScrolling = true
        viewModel.pendingUserChange = true
        isInteracting = true
        withAnimation {
            viewModel.currentPage = next
        }

        viewModel.stepEndTask?.cancel()
        viewModel.stepEndTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(700))
                viewModel.handleScrolling(false)
                viewModel.isUserScrolling = false
                isInteracting = false
            } catch { }
        }
    }
    #endif

    func triggerChange(_ currentPage: Int?) {
        guard let currentPage else {
            return
        }
        let speed = ViewModel.speeds[currentPage]
        guard speed != self.value else {
            return
        }
        onChange(speed)
    }
}

extension FullscreenSpeedControlContent {
    @Observable class ViewModel {
        var isScrolling = false
        var task: Task<Void, Never>?
        var currentPage: Int?
        @ObservationIgnored var isUserScrolling = false
        @ObservationIgnored var pendingUserChange = false
        @ObservationIgnored var isTemporarySpeedChange = false
        @ObservationIgnored private var temporarySpeed: Double?

        struct ScrollPhaseOutcome: Equatable {
            var interactionActive: Bool?
            var shouldCommit: Bool = false
        }

        #if os(macOS)
        /// Ends the scrolling state after the last scroll wheel step, in place of the scroll phase
        var stepEndTask: Task<Void, Never>?
        #endif

        private var scrollingMask: LinearGradient {
            LinearGradient(gradient: Gradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.4),
                    .init(color: .black, location: 0.6),
                    .init(color: .clear, location: 1)
                ]
            ), startPoint: .top, endPoint: .bottom)
        }

        private var staticMask: LinearGradient {
            LinearGradient(gradient: Gradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: 0.3),
                    .init(color: .black, location: 0.3),
                    .init(color: .black, location: 0.7),
                    .init(color: .clear, location: 0.7),
                    .init(color: .clear, location: 1)
                ]
            ), startPoint: .top, endPoint: .bottom)
        }

        var mask: LinearGradient {
            isScrolling ? scrollingMask : staticMask
        }

        func setCurrentPage(_ value: Double) {
            if let index = ViewModel.speeds.firstIndex(of: value),
               currentPage != index {
                currentPage = index
            }
        }

        func handleScrolling(_ isActive: Bool) {
            if isActive {
                isScrolling = isActive
            } else {
                withAnimation {
                    isScrolling = isActive
                }
            }
        }

        func handleScrollPhaseChange(from oldPhase: ScrollPhase, to newPhase: ScrollPhase) -> ScrollPhaseOutcome {
            let isUserPhase = newPhase == .tracking || newPhase == .interacting || newPhase == .decelerating
            isUserScrolling = isUserPhase
            if isUserPhase {
                pendingUserChange = true
            }

            if oldPhase == .idle && newPhase != .idle {
                handleScrolling(true)
                return ScrollPhaseOutcome(interactionActive: true)
            } else if oldPhase != .idle && newPhase == .idle {
                handleScrolling(false)
                task?.cancel()
                let shouldCommit = pendingUserChange
                pendingUserChange = false
                return ScrollPhaseOutcome(interactionActive: false, shouldCommit: shouldCommit)
            }
            return ScrollPhaseOutcome()
        }

        func prepareForExternalValueChange(temporarySpeed: Double?) {
            handleTemporarySpeed(temporarySpeed)
            task?.cancel()
            if !isUserScrolling {
                pendingUserChange = false
            }
        }

        func consumePendingUserChangeForDebounce() -> Bool {
            guard pendingUserChange else { return false }
            if !isUserScrolling {
                pendingUserChange = false
            }
            return true
        }

        func handleTemporarySpeed(_ speed: Double?) {
            isTemporarySpeedChange = speed != temporarySpeed
            temporarySpeed = speed
        }

        func handleAppear(_ value: Double) {
            setCurrentPage(value)
        }

        static let speeds: [Double] = Const.speeds.reversed()
        static let formattedSpeeds: [String] = speeds.map { speed in
            let speedText = SpeedHelper.formatSpeed(speed)
            return "\(speedText)\(speedText.count <= 1 ? "×" : "")"
        }
        static let formattedSpeedsEnumerated: [(offset: Int, element: String)] = Array(formattedSpeeds.enumerated())
    }
}

#Preview {
    FullscreenSpeedControlContent(
        value: 1,
        onChange: { _ in },
        triggerInteraction: { },
        isInteracting: .constant(false)
    )
    .previewEnvironments()
}
