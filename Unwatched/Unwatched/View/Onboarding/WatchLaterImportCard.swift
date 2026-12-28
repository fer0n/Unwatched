//
//  WatchLaterImportCard.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct WatchLaterImportCard: View {
    @AppStorage(Const.defaultVideoPlacement) private var defaultVideoPlacement: VideoPlacement = .inbox

    @Bindable var viewModel: OnboardingViewModel
    let result: OnboardingSearchResult

    private static let contentInset: CGFloat = 12
    private static let placements: [VideoPlacement] = [.inbox, .queueNext, .queueLast, .defaultPlacement]

    var body: some View {
        let isSelected = viewModel.isSelected(result)

        VStack(spacing: 0) {
            OnboardingResultRow(result: result, isSelected: isSelected) {
                withAnimation { viewModel.toggle(result) }
            }

            if isSelected {
                Divider()

                Toggle("watchLaterAddAll", isOn: $viewModel.queuesAllWatchLater)
                    .padding(.vertical, 10)

                Divider()

                HStack {
                    Text("watchLaterNewVideos")
                    Spacer()
                    Picker("watchLaterNewVideos", selection: $viewModel.newWatchLaterPlacement) {
                        ForEach(Self.placements, id: \.self) { placement in
                            Text(placement.description(defaultPlacement: defaultVideoPlacement.shortDescription))
                                .tag(placement)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    #if os(iOS)
                    // the menu button's own padding
                    .padding(.trailing, -12)
                    #endif
                }
                .padding(.vertical, 6)
            }
        }
        .padding(.horizontal, Self.contentInset)
        #if os(visionOS)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 22))
        #else
        .background(Color.insetBackgroundColor, in: RoundedRectangle(cornerRadius: 22))
        #endif
        .padding(.horizontal, OnboardingLayout.horizontalPadding - Self.contentInset)
    }
}
