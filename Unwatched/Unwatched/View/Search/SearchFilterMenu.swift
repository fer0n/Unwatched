//
//  SearchFilterMenu.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Toolbar menu that narrows search results by upload date (mirrors YouTube's /
/// SmartTube's "Upload date" search filter) and picks which sources are searched —
/// YouTube plus anything already stored in the app. Any change re-runs the active
/// search via `SearchVM`.
struct SearchFilterMenu: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()
    @Bindable var vm: SearchVM

    var body: some View {
        Menu {
            if vm.uploadDateApplies {
                Picker(selection: $vm.uploadDate) {
                    ForEach(SearchFilter.UploadDate.allCases, id: \.self) { date in
                        Text(date.label).tag(date)
                    }
                } label: {
                    Text("searchSortUploadDate")
                }
                .pickerStyle(.inline)
            }

            Section("searchSources") {
                ForEach(SearchSource.allCases) { source in
                    CheckmarkToggle(isOn: binding(for: source), systemImage: source.systemImage) {
                        source.label
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(isFiltering ? theme.color : Color.primary)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("searchSortUploadDate")
    }

    private func binding(for source: SearchSource) -> Binding<Bool> {
        Binding(
            get: { vm.isEnabled(source) },
            set: { vm.setEnabled(source, $0) }
        )
    }

    private var isFiltering: Bool {
        (vm.uploadDate != .anytime && vm.uploadDateApplies) || vm.enabledSources != SearchSource.all
    }
}
