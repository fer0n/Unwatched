//
//  TagEditChannels.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct TagBadge: Identifiable, Hashable {
    let id: PersistentIdentifier
    let name: String
    let symbol: String
}

struct PodcastsSection: View {
    @Bindable var tag: Tag
    let onChange: () -> Void

    var body: some View {
        MySection(footer: tag.podcasts.helper) {
            Picker(selection: $tag.podcasts.animation()) {
                ForEach(TagPodcasts.allCases) { podcasts in
                    Text(podcasts.title).tag(podcasts)
                }
            } label: {
                Text("podcasts")
            }
            .onChange(of: tag.podcasts) {
                onChange()
            }
        }
    }
}

struct ChannelsSection: View {
    let title: LocalizedStringKey
    let subscriptions: [Subscription]
    let otherTagsBySubscription: [PersistentIdentifier: [TagBadge]]
    let isCovered: (Subscription) -> Bool
    let toggle: (Subscription) -> Void

    private var selectedSubscriptions: [Subscription] {
        subscriptions.filter(isCovered)
    }

    private var remainingSubscriptions: [Subscription] {
        subscriptions.filter { !isCovered($0) }
    }

    var body: some View {
        MySection(title) {
            if subscriptions.isEmpty {
                Text("noSubscriptions")
                    .foregroundStyle(.secondary)
            }
            rows(for: selectedSubscriptions)
        }

        if !remainingSubscriptions.isEmpty {
            MySection {
                rows(for: remainingSubscriptions)
            }
        }
    }

    @ViewBuilder
    private func rows(for subscriptions: [Subscription]) -> some View {
        ForEach(subscriptions, id: \.persistentModelID) { subscription in
            Button {
                toggle(subscription)
            } label: {
                ChannelRow(
                    subscription: subscription,
                    otherTags: otherTagsBySubscription[subscription.persistentModelID] ?? [],
                    isCovered: isCovered(subscription)
                )
                .contentShape(.rect)
            }
            #if os(macOS)
            .buttonStyle(.plain)
            #endif
            .accessibilityAddTraits(isCovered(subscription) ? .isSelected : [])
        }
    }
}

private struct ChannelRow: View {
    let subscription: Subscription
    let otherTags: [TagBadge]
    let isCovered: Bool

    @ScaledMetric private var imageSize = 30

    var body: some View {
        HStack(spacing: 10) {
            // Color.secondary: .secondary renders as a lighter tint inside a row button
            Image(systemName: isCovered ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isCovered ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary))
                .accessibilityHidden(true)

            SubscriptionImage(
                thumbnailUrl: subscription.thumbnailUrl,
                isPodcast: subscription.isPodcast,
                size: imageSize
            )
            .accessibilityHidden(true)

            Text(subscription.displayTitle)
                .lineLimit(1)
                .foregroundStyle(Color.neutralAccentColor)
            Spacer(minLength: 0)
            ForEach(otherTags) { other in
                Image(systemName: other.symbol)
                    .foregroundStyle(Color.secondary)
                    .accessibilityLabel(other.name)
            }
        }
    }
}

/// The videos the tag names on top of its channels, behind a count. Only ever shows what is already
/// there: adding happens from a video's own menu, where the user is looking at the video rather than
/// at a list of every video the app knows.
struct TaggedVideosSection: View {
    let title: LocalizedStringKey
    let tag: Tag
    var members: KeyPath<Tag, [Video]?> = \.videos

    var body: some View {
        MySection {
            NavigationLink {
                TaggedVideosList(title: title, tag: tag, members: members)
            } label: {
                HStack {
                    Text(title)
                        .foregroundStyle(Color.neutralAccentColor)
                    Spacer()
                    Text(verbatim: "\(tag[keyPath: members]?.count ?? 0)")
                        .foregroundStyle(Color.secondary)
                }
            }
        }
    }
}
