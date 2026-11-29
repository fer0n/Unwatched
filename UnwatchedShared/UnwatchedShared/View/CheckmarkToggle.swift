//
//  CheckmarkToggle.swift
//  UnwatchedShared
//

import SwiftUI

/// A menu row whose checkmark takes the place of its icon when on.
/// A `Toggle` or `Picker` in a menu draws its checkmark in front of the icon instead.
public struct CheckmarkToggle<Title: View>: View {
    private let isOn: Bool
    private let systemImage: String
    private let action: () -> Void
    private let title: Title

    /// For a single choice out of several: `isOn` marks the selected one, `action` selects it
    public init(isOn: Bool, systemImage: String, action: @escaping () -> Void, @ViewBuilder title: () -> Title) {
        self.isOn = isOn
        self.systemImage = systemImage
        self.action = action
        self.title = title()
    }

    public init(isOn: Binding<Bool>, systemImage: String, @ViewBuilder title: () -> Title) {
        self.init(isOn: isOn.wrappedValue, systemImage: systemImage, action: { isOn.wrappedValue.toggle() }, title: title)
    }

    public var body: some View {
        Button(action: action) {
            Label {
                title
            } icon: {
                Image(systemName: isOn ? Const.checkmarkSF : systemImage)
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

public extension CheckmarkToggle where Title == Text {
    init(_ titleKey: LocalizedStringKey, systemImage: String, isOn: Binding<Bool>) {
        self.init(isOn: isOn, systemImage: systemImage) { Text(titleKey) }
    }

    init(_ titleKey: LocalizedStringKey, systemImage: String, isOn: Bool, action: @escaping () -> Void) {
        self.init(isOn: isOn, systemImage: systemImage, action: action) { Text(titleKey) }
    }

    @_disfavoredOverload
    init(_ title: String, systemImage: String, isOn: Bool, action: @escaping () -> Void) {
        self.init(isOn: isOn, systemImage: systemImage, action: action) { Text(verbatim: title) }
    }
}
