//
//  QueueStackNamer.swift
//  Unwatched
//

import FoundationModels
import SwiftData
import SwiftUI
import UnwatchedShared

/// Names stacks that mix channels after their topic; until then they go by their channels.
@MainActor final class QueueStackNamer {
    static let shared = QueueStackNamer()

    private static let maxEntries = 12
    private static let maxNameLength = 40

    private static let instructions = """
    Name a group of videos and podcast episodes someone put together to watch in a row. \
    Name the topic they share, the way one would name a folder. When they share none, name the two main topics, \
    like "Cooking & Space".

    Answer with the name only: one to three words, in the language of the titles, no quotes. \
    DO NOT use the words video, episode, podcast, stack, playlist or collection.
    """

    private var unnamable = Set<[String]>()
    private var scheduled: Task<Void, Never>?

    func schedule(_ modelContext: ModelContext) {
        scheduled?.cancel()
        scheduled = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await nameAll(modelContext)
        }
    }

    private func nameAll(_ modelContext: ModelContext) async {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        guard model.availability == .available else { return }
        let stacks = (try? modelContext.fetch(FetchDescriptor<QueueStack>())) ?? []
        for stack in stacks where !stack.isGone && needsName(stack) {
            let titles = titles(of: stack)
            guard !unnamable.contains(titles) else { continue }
            let name = await suggestName(for: titles, model: model)
            guard !Task.isCancelled else { return }
            guard let name else {
                unnamable.insert(titles)
                continue
            }
            guard !stack.isGone, needsName(stack) else { continue }
            withAnimation {
                stack.name = name
            }
            try? modelContext.save()
        }
    }

    private func needsName(_ stack: QueueStack) -> Bool {
        !stack.hasFixedName && stack.name == nil && stack.subscription == nil && stack.sourceNames.count > 1
    }

    private func titles(of stack: QueueStack) -> [String] {
        QueueStackService.members(of: stack).prefix(Self.maxEntries).compactMap { entry in
            guard let video = entry.video else { return nil }
            return "\(video.title) (\(video.sourceName ?? video.channelTitle ?? ""))"
        }
    }

    private func suggestName(for titles: [String], model: SystemLanguageModel) async -> String? {
        let prompt = "# The entries\n" + titles.map { "- \($0)" }.joined(separator: "\n")
        do {
            let session = LanguageModelSession(model: model, instructions: Self.instructions)
            let response = try await session.respond(to: prompt, options: GenerationOptions(sampling: .greedy))
            return Self.cleaned(response.content)
        } catch {
            Log.info("QueueStackNamer: \(error.localizedDescription)")
            return nil
        }
    }

    static func cleaned(_ answer: String) -> String? {
        let unwanted = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”„«»*#.:"))
        let firstLine = answer.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let name = firstLine.trimmingCharacters(in: unwanted)
        return name.isEmpty || name.count > maxNameLength ? nil : name
    }
}
