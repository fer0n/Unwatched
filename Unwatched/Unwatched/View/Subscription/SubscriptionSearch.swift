//
//  SubscriptionSearch.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct SubscriptionSearchButton: View {
    @Binding var isSearching: Bool

    var body: some View {
        Button {
            withAnimation {
                isSearching.toggle()
            }
        } label: {
            Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel("search")
    }
}

struct SubscriptionSearchField: View {
    static let rowId = "subscriptionSearchField"

    @Binding var text: String
    @FocusState private var focused: Bool
    @State private var didFocus = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("search", text: $text)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("clearText")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.insetBackgroundColor, in: .capsule)
        .listRowSeparator(.hidden)
        .myListRowBackground()
        .onAppear {
            // the row reappears on scrolling back up
            guard !didFocus else { return }
            didFocus = true
            focused = true
        }
    }
}

/// For a list of stacks whose first row is `SubscriptionSearchField` while searching
private struct SubscriptionSearchList: ViewModifier {
    let isSearching: Bool

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                // a stack's header and footer are lower than the default
                .environment(\.defaultMinListRowHeight, 1)
                .onChange(of: isSearching) {
                    // the field only exists (and takes focus) once on screen
                    guard isSearching else { return }
                    proxy.scrollTo(SubscriptionSearchField.rowId, anchor: .top)
                }
        }
    }
}

extension View {
    func subscriptionSearchList(isSearching: Bool) -> some View {
        modifier(SubscriptionSearchList(isSearching: isSearching))
    }
}

extension Sequence where Element: VideoData {
    /// An empty search matches everything
    func ids(matchingSearch text: String) -> Set<String> {
        let text = text.trimmingCharacters(in: .whitespaces)
        let number = PodcastEpisodeCache.searchedEpisodeNumber(text)
        return Set(lazy.filter {
            text.isEmpty || $0.title.localizedStandardContains(text)
                || (number != nil && $0.episodeNumber == number)
        }.map(\.youtubeId))
    }
}
