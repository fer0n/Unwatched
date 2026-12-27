//
//  CountLabel.swift
//  Unwatched
//

import SwiftUI

struct CountLabel: View {
    let text: String?
    let systemImage: String

    init(_ text: String?, systemImage: String) {
        self.text = text
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .imageScale(.small)
            if let text {
                Text(verbatim: text)
            }
        }
    }
}
