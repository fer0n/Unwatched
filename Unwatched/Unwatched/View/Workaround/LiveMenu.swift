//
//  LiveMenu.swift
//  Unwatched
//

import SwiftUI

// Workaround: SwiftUI doesn't redraw an open context menu, `UIMenu.updateVisible` does with their `element`.

struct LiveMenuToggle: View {
    let title: LocalizedStringResource
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn)
            #if !os(macOS)
            .menuActionDismissBehavior(.disabled)
        #endif
    }

    #if !os(macOS)
    var element: UIMenuElement {
        UIAction(
            title: String(localized: title),
            attributes: .keepsMenuPresented,
            state: isOn ? .on : .off
        ) { _ in isOn.toggle() }
    }
    #endif
}

struct LiveMenuPicker<Value: Hashable>: View {
    var title: LocalizedStringResource?
    @Binding var selection: Value
    let values: [Value]
    let name: (Value) -> String
    var systemImage: ((Value) -> String)?

    var body: some View {
        Section {
            ForEach(values, id: \.self) { value in
                Toggle(isOn: isSelected(value)) {
                    if let systemImage {
                        Label(name(value), systemImage: systemImage(value))
                    } else {
                        Text(name(value))
                    }
                }
            }
            #if !os(macOS)
            .menuActionDismissBehavior(.disabled)
            #endif
        } header: {
            // an inline `Picker` doesn't show its title in a menu
            if let title {
                Text(title)
            }
        }
    }

    private func isSelected(_ value: Value) -> Binding<Bool> {
        Binding { selection == value } set: { _ in selection = value }
    }

    #if !os(macOS)
    var element: UIMenuElement {
        UIMenu(
            title: title.map { String(localized: $0) } ?? "",
            options: .displayInline,
            children: values.map { value in
                UIAction(
                    title: name(value),
                    image: systemImage.flatMap { UIImage(systemName: $0(value)) },
                    attributes: .keepsMenuPresented,
                    state: value == selection ? .on : .off
                ) { _ in selection = value }
            }
        )
    }
    #endif
}

#if !os(macOS)
extension UIMenu {
    convenience init(title: String, subtitle: String, children: [UIMenuElement]) {
        self.init(title: title, children: children)
        self.subtitle = subtitle
    }

    /// Gives the submenus of an open context menu the content of those in `menus` with the same title.
    static func updateVisible(_ menus: [UIMenu]) {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        for interaction in windows.flatMap(\.contextMenuInteractions) {
            interaction.updateVisibleMenu { $0.updated(from: menus) }
        }
    }

    private func updated(from menus: [UIMenu]) -> UIMenu {
        guard let menu = menus.first(where: { $0.title == title }) else {
            return replacingChildren(children.map { ($0 as? UIMenu)?.updated(from: menus) ?? $0 })
        }
        let updated = replacingChildren(menu.children)
        updated.subtitle = menu.subtitle
        return updated
    }
}

private extension UIView {
    var contextMenuInteractions: [UIContextMenuInteraction] {
        interactions.compactMap { $0 as? UIContextMenuInteraction } + subviews.flatMap(\.contextMenuInteractions)
    }
}
#endif
