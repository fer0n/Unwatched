//
//  QueueTagMenu.swift
//  UnwatchedTV
//

import SwiftUI
import UnwatchedShared

struct QueueTagMenu: View {
    let tags: [Tag]
    @Binding var selection: Tag?

    var body: some View {
        Menu {
            CheckmarkToggle("allVideos", systemImage: "list.bullet", isOn: selection == nil) {
                selection = nil
            }
            ForEach(tags) { tag in
                CheckmarkToggle(tag.name, systemImage: tag.displaySymbol, isOn: selection == tag) {
                    selection = tag
                }
            }
        } label: {
            if let selection {
                Label(selection.name, systemImage: selection.displaySymbol)
            } else {
                Label("tags", systemImage: Const.tagSF)
            }
        }
    }
}
