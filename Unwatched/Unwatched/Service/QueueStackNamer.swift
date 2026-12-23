//
//  QueueStackNamer.swift
//  Unwatched
//

import FoundationModels
import SwiftData
import SwiftUI
import UnwatchedShared

/// Names stacks after what their titles share, else after their topic; until then they go by their
/// channels. Ones that follow a channel are named by `ChannelStacks`.
@MainActor final class QueueStackNamer {
    static let shared = QueueStackNamer()

    private static let maxEntries = 12
    private static let maxNameLength = 40
    private static let maxSeriesNameLength = 60

    private static let instructions = """
    Name a group of videos and podcast episodes someone put together to watch in a row. \
    Name what they share, as short as a folder name: one or two words. \
    When they are parts of a series, use the series' name, shortened to its key words. \
    When they share nothing, name the main topic.

    Answer with the name only, in the language of the titles, no quotes. \
    DO NOT use the words video, episode, podcast, part, series, stack, playlist or collection.

    Examples of good names: "Roman Empire", "Smartphones", "Bread Baking".
    """

    private static let singleSourceInstructions = """


    Everything is from the same channel, which is shown next to the name: DO NOT use the channel's name, \
    be specific about what these entries are about.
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
        let stacks = (try? modelContext.fetch(FetchDescriptor<QueueStack>())) ?? []
        for stack in stacks where !stack.isGone && needsName(stack) {
            let sources = stack.sourceNames
            let otherNames = stacks.filter { !$0.isGone && $0 !== stack }.map(\.displayName)
            let videoTitles = QueueStackService.members(of: stack).compactMap(\.video?.title)
            if let series = Self.seriesName(in: videoTitles), !Self.isTaken(series, by: sources + otherNames) {
                setName(series, of: stack, modelContext: modelContext)
                continue
            }

            guard model.availability == .available else { continue }
            let titles = titles(of: stack, withSource: sources.count > 1)
            guard !unnamable.contains(titles) else { continue }
            let name = await suggestName(for: titles, sources: sources, avoiding: otherNames, model: model)
            guard !Task.isCancelled else { return }
            guard let name else {
                unnamable.insert(titles)
                continue
            }
            guard !stack.isGone, needsName(stack) else { continue }
            setName(name, of: stack, modelContext: modelContext)
        }
    }

    private func setName(_ name: String, of stack: QueueStack, modelContext: ModelContext) {
        withAnimation {
            stack.name = name
        }
        try? modelContext.save()
    }

    private func needsName(_ stack: QueueStack) -> Bool {
        !stack.hasFixedName && stack.name == nil && stack.subscription == nil
            && QueueStackService.members(of: stack).count > 1
    }

    private func titles(of stack: QueueStack, withSource: Bool) -> [String] {
        QueueStackService.members(of: stack).prefix(Self.maxEntries).compactMap { entry in
            guard let video = entry.video else { return nil }
            guard withSource else { return video.title }
            return "\(video.title) (\(video.sourceName ?? video.channelTitle ?? ""))"
        }
    }

    /// `nil` when all it comes up with is a channel's name or one of `otherNames`.
    private func suggestName(
        for titles: [String],
        sources: [String],
        avoiding otherNames: [String],
        model: SystemLanguageModel
    ) async -> String? {
        var instructions = Self.instructions
        var prompt = "# The entries\n" + titles.map { "- \($0)" }.joined(separator: "\n")
        if sources.count == 1 {
            instructions += Self.singleSourceInstructions
            prompt = "# The channel\n\(sources[0])\n\n" + prompt
        }
        do {
            let session = LanguageModelSession(model: model, instructions: instructions)
            let options = GenerationOptions(sampling: .greedy)
            let response = try await session.respond(to: prompt, options: options)
            guard let name = Self.cleaned(response.content) else { return nil }
            let taken = sources + otherNames
            if !Self.isTaken(name, by: taken) { return name }

            let retry = "\"\(name)\" is already in use. Answer with a different, more specific name."
            let secondName = Self.cleaned(try await session.respond(to: retry, options: options).content)
            return secondName.flatMap { Self.isTaken($0, by: taken) ? nil : $0 }
        } catch {
            Log.info("QueueStackNamer: \(error.localizedDescription)")
            return nil
        }
    }

    /// Taken as is, since the model garbles names it shortens.
    static func seriesName(in titles: [String]) -> String? {
        SeriesTitle.sharedName(of: titles, maxLength: maxSeriesNameLength)
    }

    static func isTaken(_ name: String, by others: [String]) -> Bool {
        others.contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    static func cleaned(_ answer: String) -> String? {
        let unwanted = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”„«»*#.:"))
        let firstLine = answer.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let name = firstLine.trimmingCharacters(in: unwanted)
        return name.isEmpty || name.count > maxNameLength ? nil : name
    }
}
