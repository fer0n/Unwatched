//
//  SheetButtonStyle.swift
//  Unwatched
//

import SwiftUI

extension View {
    func sheetButtonStyle(prominent: Bool, tint: Color, contrast: Color) -> some View {
        modifier(SheetButtonStyle(prominent: prominent, tint: tint, contrast: contrast))
    }
}

private struct SheetButtonStyle: ViewModifier {
    let prominent: Bool
    let tint: Color
    let contrast: Color

    func body(content: Content) -> some View {
        Group {
            #if os(visionOS)
            if prominent {
                content.buttonStyle(.borderedProminent).foregroundStyle(contrast)
            } else {
                content.buttonStyle(.bordered)
            }
            #else
            if prominent {
                content.buttonStyle(.glassProminent).foregroundStyle(contrast)
            } else {
                content.buttonStyle(.glass)
            }
            #endif
        }
        .tint(tint)
        .controlSize(.large)
        .buttonBorderShape(.capsule)
    }
}
