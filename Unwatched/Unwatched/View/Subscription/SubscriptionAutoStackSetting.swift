//
//  SubscriptionAutoStackSetting.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Keeps the channel's queued videos together in queue stacks, one for each series.
struct SubscriptionAutoStackSetting: View {
    @Environment(\.modelContext) private var modelContext

    let subscription: Subscription
    var preferring: QueueStack?

    var body: some View {
        let isOn = subscription.autoStack
        Button {
            setAutoStack(!isOn)
        } label: {
            MenuItemLabel(
                title: "autoStack",
                value: isOn ? String(localized: "on") : nil,
                systemImage: Const.queueStackSF
            )
        }
        #if !os(macOS)
        .menuActionDismissBehavior(.disabled)
        #endif
        .accessibilityHint("autoStackInfo")
    }

    private func setAutoStack(_ isOn: Bool) {
        withAnimation {
            QueueStackService.setAutoStack(isOn, for: subscription, preferring: preferring, modelContext: modelContext)
            try? modelContext.save()
        }
    }
}
