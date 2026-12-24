//
//  SubscriptionAutoStackSetting.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Keeps the channel's queued videos together in queue stacks, one for each series.
struct SubscriptionAutoStackSetting: View {
    @CloudStorage(Const.unwatchedPremiumAcknowledged) private var premium: Bool = false
    @Environment(\.modelContext) private var modelContext

    let subscription: Subscription

    var body: some View {
        let isOn = subscription.autoStack
        Button {
            guard isOn || guardPremium("stacks") else { return }
            setAutoStack(!isOn)
        } label: {
            MenuItemLabel(
                title: "autoStack",
                value: isOn ? String(localized: "on") : nil,
                systemImage: Const.queueStackSF
            )
        }
        #if !os(macOS)
        .menuActionDismissBehavior(isOn || premium ? .disabled : .automatic)
        #endif
        .accessibilityHint("autoStackInfo")
        .containsPremium(!isOn)
    }

    private func setAutoStack(_ isOn: Bool) {
        withAnimation {
            QueueStackService.setAutoStack(isOn, for: subscription, modelContext: modelContext)
            try? modelContext.save()
        }
    }
}
