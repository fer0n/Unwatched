//
//  SubscriptionAutoStackSetting.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Keeps the channel's queued videos together in one queue stack.
struct SubscriptionAutoStackSetting: View {
    @Environment(\.modelContext) private var modelContext

    let subscription: Subscription
    var preferring: QueueStack?

    var body: some View {
        Toggle(isOn: Binding(get: { subscription.autoStack }, set: setAutoStack)) {
            Label("autoStack", systemImage: Const.queueStackSF)
        }
        .accessibilityHint("autoStackInfo")
    }

    private func setAutoStack(_ isOn: Bool) {
        withAnimation {
            QueueStackService.setAutoStack(isOn, for: subscription, preferring: preferring, modelContext: modelContext)
            try? modelContext.save()
        }
    }
}
