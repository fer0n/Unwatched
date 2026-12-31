//
//  QueueStackMenu.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

enum QueueStackTarget {
    case existing(PersistentIdentifier)
    case new(QueueEnd, order: QueueStackOrder = .manual, autoFill: QueueStackAutoFill? = nil)

    enum QueueEnd {
        case next, last
    }
}

struct QueueStackAutoFill {
    let sourceId: PersistentIdentifier
    var keepReady = Const.stackKeepReadyDefault
    var skipWatched = true
    var newestFirstInManualOrder = false
}

struct QueueStackMenu: View {
    @CloudStorage(Const.unwatchedPremiumAcknowledged) private var premium: Bool = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.queueFilter) private var queueFilter
    @Environment(\.videoListContext) private var listContext
    @Environment(\.autoFillSourceOverride) private var autoFillSourceOverride
    @Environment(NavigationManager.self) private var navManager
    @Environment(\.rowMenuStacks) private var providedStacks
    @Environment(\.rowQueueEntry) private var providedEntry

    let videoData: VideoData
    let addToStack: (QueueStackTarget) -> Void

    var body: some View {
        let entry = entry
        if let entry, entry.isStacked {
            Button("removeFromStack", systemImage: "square.stack.3d.up.slash") {
                guard let entry = queueEntry(entry) else { return }
                withAnimation {
                    QueueStackService.remove(entry, modelContext: modelContext)
                    try? modelContext.save()
                }
            }
        } else if !premium {
            Button {
                _ = guardPremium("stacks")
            } label: {
                addToStackLabel
            }
            .containsPremium()
        } else {
            let stacks = stacks
            Menu {
                Section {
                    Button("createStack", systemImage: "plus", action: createStack)
                    if listContext == .queue, let entry {
                        Button("stackWithAbove", systemImage: "square.2.layers.3d.top.filled") {
                            stackWithAbove(entry)
                        }
                    }
                }
                Section {
                    let names = Self.distinctNames(stacks.map(\.listName))
                    ForEach(Array(zip(stacks, names)), id: \.0.persistentModelID) { stack, name in
                        Button(name) {
                            addToStack(.existing(stack.persistentModelID))
                        }
                    }
                }
            } label: {
                addToStackLabel
            }
        }
    }

    private var addToStackLabel: some View {
        Label {
            Text("addToStack")
        } icon: {
            Image("custom.square.stack.3d.up.fill.badge.plus")
        }
    }

    /// Numbers repeated names: "Channel", "Channel 2".
    static func distinctNames(_ names: [String]) -> [String] {
        var counts = [String: Int]()
        return names.map { name in
            let count = counts[name, default: 0] + 1
            counts[name] = count
            return count == 1 ? name : "\(name) \(count)"
        }
    }

    private func createStack() {
        let subscription = video?.subscription ?? knownChannel
        let ownSource = subscription.flatMap { $0.canAutoFill ? $0.persistentModelID : nil }
        navManager.createStackRequest = CreateStackRequest(
            sourceId: autoFillSourceOverride ?? ownSource,
            addToStackAfterDismiss: addToStack
        )
    }

    private var knownChannel: Subscription? {
        (videoData as? SendableVideo)?.youtubeChannelId.flatMap {
            ChannelLookup.fetchRegularChannel($0, in: modelContext)
        }
    }

    private var video: Video? {
        VideoService.existingVideoModel(from: videoData, modelContext: modelContext)
            ?? VideoService.getVideo(for: videoData.youtubeId, modelContext: modelContext)
    }

    private var entry: RowQueueEntry? {
        if let providedEntry { return providedEntry }
        guard let video else { return nil }
        return (try? modelContext.fetch(QueueEntry.descriptor(for: video.persistentModelID)))?.first
            .map(RowQueueEntry.init)
    }

    private func queueEntry(_ entry: RowQueueEntry) -> QueueEntry? {
        modelContext.resolvedModel(withID: entry.id)
    }

    private var stacks: [QueueStack] {
        let stacks = providedStacks ?? (try? modelContext.fetch(FetchDescriptor<QueueStack>())) ?? []
        return stacks
            .filter { stack in
                !stack.isGone && QueueStackService.hasMembers(stack)
            }
            .sorted { ($0.createdDate ?? .distantPast) < ($1.createdDate ?? .distantPast) }
    }

    private func stackWithAbove(_ rowEntry: RowQueueEntry) {
        guard let entry = queueEntry(rowEntry) else { return }
        let visible = queueFilter.entries(modelContext)
        guard let index = visible.firstIndex(where: { $0 === entry }), index > 0 else { return }
        withAnimation {
            QueueStackService.stack([entry], onto: visible[index - 1], modelContext: modelContext)
            try? modelContext.save()
        }
        QueueStackNamer.shared.schedule(modelContext)
    }
}
