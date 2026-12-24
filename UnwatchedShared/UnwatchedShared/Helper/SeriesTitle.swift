//
//  SeriesTitle.swift
//  UnwatchedShared
//

import Foundation

/// A series' name is the stretch between punctuation that its titles share: "Titanic: The Tragedy Begins (Part 1)"
public struct SeriesTitle {
    struct Word {
        let key: String
        let range: Range<String.Index>
        /// Follows punctuation or a number that was taken out
        var startsSegment: Bool
    }

    private struct Marker {
        let words: Range<Int>
        let number: Int
        /// The 3 of "(1/3)"
        var total: Int?
        /// "part" or "/3", which the other parts have too. `nil` for a number that may mean something else.
        var style: String?
    }

    let title: String
    let part: Int?
    let explicitPartStyle: String?
    let partTotal: Int?
    /// Without the episode's and the part's number
    let words: [Word]

    init(_ title: String) {
        self.title = title
        var words = Self.words(of: title)
        if title.prefix(24).contains(where: \.isNumber), let counter = title.prefixMatch(of: Self.episodeCounter) {
            let rest = words.filter { $0.range.lowerBound >= counter.range.upperBound }
            if !rest.isEmpty {
                words = rest
                words[0].startsSegment = true
            }
        }
        let marker = Self.partMarker(in: words, title: title)
        if let marker {
            words.removeSubrange(marker.words)
            if marker.words.lowerBound < words.count {
                words[marker.words.lowerBound].startsSegment = true
            }
        }
        part = marker?.number
        partTotal = marker?.total
        explicitPartStyle = marker?.style
        self.words = words
    }

    public static func sharedName(of titles: [String], maxLength: Int) -> String? {
        let titles = titles.map(SeriesTitle.init)
        guard titles.count > 1, let first = titles.first,
              let run = first.sharedRun(with: titles.dropFirst(), maxLength: maxLength) else {
            return nil
        }
        return first.name(run)
    }

    // MARK: - Shared words

    func sharedRun(with others: some Collection<SeriesTitle>, maxLength: Int = .max) -> Range<Int>? {
        var best: Range<Int>?
        for start in words.indices where words[start].startsSegment {
            for end in stride(from: words.count, to: start + (best?.count ?? 0), by: -1) where endsSegment(end) {
                let run = start..<end
                if name(run).contains(where: \.isLetter), name(run).count <= maxLength,
                   others.allSatisfy({ $0.contains(words[run]) }) {
                    best = run
                    break
                }
            }
        }
        return best
    }

    func contains(_ run: ArraySlice<Word>) -> Bool {
        guard run.count <= words.count else { return false }
        return (0...words.count - run.count).contains { start in
            let end = start + run.count
            return words[start].startsSegment && endsSegment(end)
                && words[start..<end].elementsEqual(run) { $0.key == $1.key }
        }
    }

    /// What's between punctuation: every shared run starts with one of these.
    var segments: [String] {
        let starts = words.indices.filter { words[$0].startsSegment }
        return zip(starts, starts.dropFirst() + [words.count]).map { start, end in
            words[start..<end].map(\.key).joined(separator: " ")
        }
    }

    private func endsSegment(_ end: Int) -> Bool {
        end == words.count || words[end].startsSegment
    }

    func name(_ run: Range<Int>) -> String {
        String(title[words[run.lowerBound].range.lowerBound..<words[run.upperBound - 1].range.upperBound])
    }

    // MARK: - Parsing

    /// "733. ", "#12 ", "11.29-", "Episode 694: ", "S10 Ep146: ", "GAG586: "
    nonisolated(unsafe) private static let episodeCounter =
        // swiftlint:disable:next line_length
        /(?i)\s*(?:#\d+[.:]?\s+|\d{1,3}(?:\.\d+)?(?:[.:]\s+|\s*[-–—]\s*)|(?:(?:(?:episode|episodio|épisode|ep|folge|odcinek|show|case)\.?\s*#?|\p{L}{1,4})\d+\s*)+[:.\-–—|]\s*)/

    private static let partWords: Set<String> = [
        "part", "parts", "pt", "ep", "teil", "parte", "partie", "czesc", "cz"
    ]

    /// These count parts too, but as often a show's episodes
    private static let episodeWords: Set<String> = ["episode", "episodio", "folge", "odcinek", "chapter", "kapitel"]

    private static let numberWords: [String: Int] = {
        let languages = [
            "one two three four five six seven eight nine ten",
            "eins zwei drei vier funf sechs sieben acht neun zehn",
            "uno dos tres cuatro cinco seis siete ocho nueve diez",
            "un deux trois quatre cinq six sept huit neuf dix"
        ]
        let pairs = languages.flatMap { $0.split(separator: " ").enumerated().map { (String($1), $0 + 1) } }
        return Dictionary(pairs) { first, _ in first }
    }()

    private static func partMarker(in words: [Word], title: String) -> Marker? {
        func isSlash(after index: Int) -> Bool {
            index + 1 < words.count
                && title[words[index].range.upperBound..<words[index + 1].range.lowerBound] == "/"
        }

        func endOfCount(at index: Int) -> Int {
            if isSlash(after: index) { return index + 2 }
            let hasTotal = index + 2 < words.count && words[index + 1].key == "of" && Int(words[index + 2].key) != nil
            return hasTotal ? index + 3 : index + 1
        }

        // "Part 1", "Pt. II", "Part One", "Part 1/2", "Part 1 of 2"
        for index in words.indices.dropLast() where partWords.contains(words[index].key) {
            let next = words[index + 1]
            guard let number = number(next, in: title) ?? numberWords[next.key] else { continue }
            let end = endOfCount(at: index + 1)
            return Marker(
                words: index..<end,
                number: number,
                total: end > index + 2 ? Int(words[end - 1].key) : nil,
                style: words[index].key
            )
        }
        // "Episode 1/3", "Episode 1 of 3"
        for index in words.indices.dropLast() where episodeWords.contains(words[index].key) {
            let end = endOfCount(at: index + 1)
            if end > index + 2, end == words.count || words[end].startsSegment,
               let number = number(words[index + 1], in: title), let total = Int(words[end - 1].key),
               number <= total, total < 100 {
                return Marker(words: index..<end, number: number, total: total, style: "/\(total)")
            }
        }
        // "(2/4)"
        for index in words.indices where isSlash(after: index) {
            if let number = Int(words[index].key), let total = Int(words[index + 1].key),
               number <= total, total < 100 {
                return Marker(words: index..<index + 2, number: number, total: total, style: "/\(total)")
            }
        }
        return bareMarker(in: words, title: title)
    }

    private static func bareMarker(in words: [Word], title: String) -> Marker? {
        // "The Other Latif: Episode 1"
        for index in words.indices.dropLast() where index > 0 && episodeWords.contains(words[index].key) {
            if let number = number(words[index + 1], in: title) {
                return Marker(words: index..<index + 2, number: number)
            }
        }
        // "Let's Play Zelda #4: The Castle"
        for index in words.indices.dropFirst() {
            if title[..<words[index].range.lowerBound].last == "#", let number = Int(words[index].key) {
                return Marker(words: index..<index + 1, number: number)
            }
        }
        // "Mania for Subjugation IV", "Cuban Missile Crisis | On the Brink | 3"
        if words.count > 1, let number = number(words[words.count - 1], in: title), number < 100 {
            return Marker(words: words.count - 1..<words.count, number: number)
        }
        return nil
    }

    private static func number(_ word: Word, in title: String) -> Int? {
        Int(word.key) ?? romanNumber(title[word.range])
    }

    private static func romanNumber(_ text: Substring) -> Int? {
        let values = text.compactMap { ["I": 1, "V": 5, "X": 10][$0] }
        guard !values.isEmpty, values.count == text.count else { return nil }
        return zip(values, values.dropFirst() + [0]).reduce(0) { $0 + ($1.0 < $1.1 ? -$1.0 : $1.0) }
    }

    private static func words(of title: String) -> [Word] {
        var result = [Word]()
        var gapStart = title.startIndex
        var index = title.startIndex
        while index < title.endIndex {
            guard title[index].isLetter || title[index].isNumber else {
                index = title.index(after: index)
                continue
            }
            let end = endOfWord(from: index, in: title)
            let gap = title[gapStart..<index].filter { !$0.isWhitespace }
            let isShortForm = gap == "." && (result.last?.key.count ?? 0) < 4 // "Dr. Phil", "U.S."
            result.append(Word(
                key: title[index..<end]
                    .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                    .replacingOccurrences(of: "’", with: "'"),
                range: index..<end,
                startsSegment: result.isEmpty || !(["", "&", "'", "’"].contains(gap) || isShortForm)
            ))
            gapStart = end
            index = end
        }
        return result
    }

    /// Apostrophes and hyphens stay within a word: "Britain’s", "Cover-Up"
    private static func endOfWord(from start: String.Index, in title: String) -> String.Index {
        var end = start
        while end < title.endIndex {
            let char = title[end]
            let next = title.index(after: end)
            guard char.isLetter || char.isNumber
                    || ("'’-".contains(char) && next < title.endIndex && title[next].isLetter) else { break }
            end = next
        }
        return end
    }
}
