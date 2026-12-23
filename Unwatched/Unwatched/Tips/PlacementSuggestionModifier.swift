//
//  PlacementSuggestionModifier.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

private struct PlacementSuggestionModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppNotificationVM.self) private var appNotificationVM

    private let suggestion = PlacementSuggestion.shared

    func body(content: Content) -> some View {
        content
            .onChange(of: suggestion.pending) { _, pending in
                guard let pending else { return }
                suggestion.pending = nil
                show(pending)
            }
    }

    private func show(_ pending: PlacementSuggestion.Suggestion) {
        appNotificationVM.show(AppNotificationData(
            title: pending.placement.suggestionTitle,
            subtitle: pending.title,
            icon: pending.placement.systemName,
            timeout: 8,
            action: AppNotificationAction(label: pending.placement.suggestionAction) {
                accept(pending)
            }
        ))
    }

    private func accept(_ pending: PlacementSuggestion.Suggestion) {
        guard let sub: Subscription = modelContext.resolvedModel(withID: pending.subscriptionId) else { return }
        let previous = sub.videoPlacement
        setPlacement(pending.placement, sub)
        Signal.log(
            "Placement.Suggestion",
            parameters: ["action": "accepted", "placement": "\(pending.placement)"]
        )

        appNotificationVM.show(AppNotificationData(
            title: pending.placement.suggestionDoneTitle,
            subtitle: pending.title,
            icon: Const.checkmarkSF,
            timeout: 5,
            action: AppNotificationAction(label: "undo") {
                guard let sub: Subscription = modelContext.resolvedModel(withID: pending.subscriptionId) else { return }
                setPlacement(previous, sub)
            }
        ))
    }

    private func setPlacement(_ placement: VideoPlacement, _ sub: Subscription) {
        sub.videoPlacement = placement
        try? modelContext.save()
    }
}

private extension VideoPlacement {
    var suggestionTitle: LocalizedStringKey {
        switch self {
        case .queueLast: "placementSuggestionQueueLast"
        case .nothing: "placementSuggestionNothing"
        default: "placementSuggestionQueueNext"
        }
    }

    var suggestionDoneTitle: LocalizedStringKey {
        switch self {
        case .queueLast: "placementSuggestionQueueLastDone"
        case .nothing: "placementSuggestionNothingDone"
        default: "placementSuggestionQueueNextDone"
        }
    }

    var suggestionAction: LocalizedStringKey {
        self == .nothing ? "placementSuggestionStop" : "placementSuggestionAlways"
    }
}

extension View {
    func placementSuggestion() -> some View {
        modifier(PlacementSuggestionModifier())
    }
}
