//
//  TitleFilterContent.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct TitleFilterContent: View {
    @Binding var filterText: String
    @Binding var mediaListVM: MediaListVM
    @Binding var allowOnMatch: Bool

    var filter: Predicate<Video>?

    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack {
            VStack(spacing: 0) {
                TitleFilterModePicker(allowOnMatch: $allowOnMatch)
                    .frame(minHeight: KeywordListEditor.cardRowHeight)

                Divider()

                KeywordListEditor(text: $filterText, showsDividers: true)
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
            #if !os(visionOS)
            .background(Color.insetBackgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            #endif

            TitleFilterFooter(allowOnMatch: allowOnMatch)
                .foregroundStyle(.secondary)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.bottom, 15)
        }
        #if os(visionOS)
        .hoverEffect(.empty)
        #endif
        .myListRowBackground()
        .listRowSeparator(.hidden)
        .requiresPremium(filterText.isEmpty, feature: "titleFilter")
        .task {
            updateFilterStrings()
            let sorting = [SortDescriptor<Video>(\.publishedDate, order: .reverse)]
            mediaListVM.setSorting(sorting)
            mediaListVM.filter = filter
            await mediaListVM.updateData()
        }
        .onChange(of: filterText) { _, _ in
            task?.cancel()
            task = Task {
                do {
                    try await Task.sleep(for: .milliseconds(800))
                    updateFilterStrings()
                    await mediaListVM.updateData(force: true)
                } catch { }
            }
        }

        MediaListViewAsync(mediaListVM: $mediaListVM)

        if !mediaListVM.isLoading && !filterStrings.isEmpty {
            HiddenEntriesInfo("hiddenEntriesManualFilter \(mediaListVM.initialBatchSize)")
        }

        AsyncPlaceholderWorkaround(mediaListVM: $mediaListVM)
            .listRowSeparator(.hidden)
    }

    func updateFilterStrings() {
        let filterStrings = filterStrings
        mediaListVM.manualFilter = { video in
            filterStrings.contains(where: { filter in
                video.title.localizedStandardContains(filter)
            })
        }
    }

    var filterStrings: [String] {
        filterText.commaSeparatedKeywords
    }
}

struct TitleFilterFooter: View {
    var allowOnMatch: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("mediaTitleFilterFooter")
            Text(allowOnMatch ? "titleFilterContainsFooter" : "titleFilterDoesNotContainFooter")
        }
    }
}

struct TitleFilterModePicker: View {
    @Binding var allowOnMatch: Bool

    var body: some View {
        Picker("filterMode", selection: $allowOnMatch) {
            Text("contains")
                .tag(true)
            Text("doesNotContain")
                .tag(false)
        }
        .pickerStyle(.menu)
    }
}
