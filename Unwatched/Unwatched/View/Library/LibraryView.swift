//
//  LibraryView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

struct LibraryView: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()

    @Environment(NavigationManager.self) private var navManager

    @State var subManager = SubscribeManager()

    var body: some View {
        let topListItemId = NavigationManager.getScrollId("library")
        @Bindable var navManager = navManager

        NavigationStack(path: $navManager.presentedLibrary) {
            ZStack {
                MyBackgroundColor()

                List {
                    Group {
                        if YearReviewPromo.shared.showsLibraryRow {
                            YearReviewLibraryRow()
                        }
                        LibraryVideoSection()
                            .id(topListItemId)
                        LibraryTagSection()
                        SubscriptionListSection(subManager: $subManager,
                                                theme: theme)
                    }
                    #if os(macOS)
                    .listRowSeparator(.hidden)
                    .listSectionSeparator(.hidden)
                    #endif
                }
                .scrollContentBackground(.hidden)
                .onAppear {
                    navManager.topListItemId = topListItemId
                }
                .myNavigationTitle("library")
                .toolbar {
                    #if os(iOS) || os(visionOS)
                    settingsToolbarButton
                    #endif
                    RefreshToolbarContent()
                }
            }
            .myTint()
            .libraryDestination()
        }
        .tint(navManager.lastLibrarySubscriptionId == nil ? theme.color : .neutralAccentColor)
    }

    var settingsToolbarButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            NavigationLink(value: LibraryDestination.settings) {
                Image(systemName: Const.settingsViewSF)
                    .fontWeight(.bold)
                    .accessibilityLabel("settings")
            }
            #if os(visionOS)
            .foregroundStyle(theme.contrastColor)
            #endif
        }
    }
}

#Preview {
    LibraryView()
        .previewEnvironments()
}
