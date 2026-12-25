//
//  CreateStackSheet.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

extension EnvironmentValues {
    @Entry var autoFillSourceOverride: PersistentIdentifier?
}

struct CreateStackRequest: Identifiable {
    let id = UUID()
    let sourceId: PersistentIdentifier?
    let addToStackAfterDismiss: (QueueStackTarget) -> Void
}

/// On `MenuView`, as a row's sheet closes with its swipe actions
private struct CreateStackSheet: ViewModifier {
    @Environment(NavigationManager.self) private var navManager
    @State private var onDismiss: (() -> Void)?

    func body(content: Content) -> some View {
        @Bindable var navManager = navManager

        content
            .sheet(item: $navManager.createStackRequest, onDismiss: handleDismiss) { request in
                CreateStackView(sourceId: request.sourceId) { target in
                    onDismiss = { request.addToStackAfterDismiss(target) }
                }
            }
    }

    private func handleDismiss() {
        onDismiss?()
        onDismiss = nil
    }
}

extension View {
    func createStackSheet() -> some View {
        modifier(CreateStackSheet())
    }
}
