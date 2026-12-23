//
//  RenameStackAlert.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

private struct RenameStackAlert: ViewModifier {
    @Environment(NavigationManager.self) private var navManager
    @Environment(\.modelContext) private var modelContext
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: navManager.renamedStack) { _, stack in
                if let stack {
                    name = stack.name ?? ""
                }
            }
            .alert(
                "renameStack",
                isPresented: Binding(
                    get: { navManager.renamedStack != nil },
                    set: { if !$0 { navManager.renamedStack = nil } }
                ),
                presenting: navManager.renamedStack
            ) { stack in
                TextField(stack.automaticName, text: $name)
                Button("save") { rename(stack) }
                Button("cancel", role: .cancel) { }
            }
    }

    private func rename(_ stack: QueueStack) {
        guard !stack.isGone else { return }
        withAnimation {
            stack.rename(to: name)
            QueueStackService.nameSeriesStack(stack, modelContext: modelContext)
        }
        try? modelContext.save()
        QueueStackNamer.shared.schedule(modelContext)
    }
}

extension View {
    func renameStackAlert() -> some View {
        modifier(RenameStackAlert())
    }
}
