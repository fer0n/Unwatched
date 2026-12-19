//
//  CheckmarkToggle.swift
//  UnwatchedShared
//

import SwiftUI

/// For a lone on/off row in a menu: a `Toggle`'s checkmark would indent all the other rows.
public struct CheckmarkToggle: View {
    private let titleKey: LocalizedStringKey
    private let systemImage: String
    private let isOn: Bool
    private let action: () -> Void

    public init(_ titleKey: LocalizedStringKey, systemImage: String, isOn: Bool, action: @escaping () -> Void) {
        self.titleKey = titleKey
        self.systemImage = systemImage
        self.isOn = isOn
        self.action = action
    }

    public init(_ titleKey: LocalizedStringKey, systemImage: String, isOn: Binding<Bool>) {
        self.init(titleKey, systemImage: systemImage, isOn: isOn.wrappedValue) { isOn.wrappedValue.toggle() }
    }

    public var body: some View {
        Button(action: action) {
            Label(titleKey, systemImage: isOn ? Const.checkmarkSF : systemImage)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
