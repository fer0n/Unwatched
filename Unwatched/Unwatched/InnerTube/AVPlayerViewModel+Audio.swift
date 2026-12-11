import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    func handleAudioLanguageChange(_ lang: String) {
        guard !lang.isEmpty else { return }
        guard let item = avPlayer.currentItem else { return }
        Task { await self.selectAudioTrack(lang, for: item) }
    }

    func selectOriginalAudioTrack(for item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
        guard group.options.count > 1 else { return }

        let languages = group.options.compactMap { opt -> (code: String, name: String)? in
            guard let code = opt.locale?.language.languageCode?.identifier else { return nil }
            return (code: code, name: opt.displayName)
        }
        let (detectedLang, currentLang) = await MainActor.run { (originalAudioLanguage, player.selectedAudioLanguage) }
        await MainActor.run { player.availableAudioLanguages = languages }

        // On a quality switch the item is replaced but the user's language choice should survive.
        if !currentLang.isEmpty,
           let existing = group.options.first(where: { $0.locale?.language.languageCode?.identifier == currentLang }) {
            await MainActor.run { item.select(existing, in: group) }
            return
        }

        // Initial load: prefer the video's detected original language.
        if let lang = detectedLang,
           let byLang = group.options.first(where: { $0.locale?.language.languageCode?.identifier == lang || $0.locale?.identifier == lang }) {
            Log.player.info("[AVPlayerView] selecting audio by lang '\(lang)': \(byLang.displayName)")
            await MainActor.run {
                item.select(byLang, in: group)
                player.reportAudioLanguage(byLang.locale?.language.languageCode?.identifier ?? "")
            }
            return
        }

        // Language unknown or not found — use AVFoundation characteristics to identify
        // the original (non-dubbed) track, mirroring SmartTubeIOS's approach.
        let option = originalAudioOption(in: group)
        if let option {
            Log.player.info("[AVPlayerView] selecting audio via characteristic detection: \(option.displayName) locale=\(option.locale?.identifier ?? "nil")")
            await MainActor.run {
                item.select(option, in: group)
                player.reportAudioLanguage(option.locale?.language.languageCode?.identifier ?? "")
            }
        }
    }

    private func originalAudioOption(in group: AVMediaSelectionGroup) -> AVMediaSelectionOption? {
        // Phase 1: isMainProgramContent — authoritative, but only when it discriminates.
        // YouTube sometimes sets it on every dubbed track, making it useless in that case.
        let mainContent = group.options.filter { $0.hasMediaCharacteristic(.isMainProgramContent) }
        if !mainContent.isEmpty && mainContent.count < group.options.count {
            return mainContent.first
        }
        // Phase 2: HLS DEFAULT=YES — the track the manifest marks as default.
        if let def = group.defaultOption, group.options.contains(where: { $0 === def }) {
            return def
        }
        // Phase 3: non-auxiliary — AI-dubbed tracks carry isAuxiliaryContent; the original does not.
        let nonAuxiliary = group.options.filter { !$0.hasMediaCharacteristic(.isAuxiliaryContent) }
        if nonAuxiliary.count == 1 { return nonAuxiliary.first }
        // Phase 4: YouTube appends the creator's original audio last when AI dubs are present.
        return group.options.last
    }

    private func selectAudioTrack(_ lang: String, for item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
        let option = group.options.first { $0.locale?.language.languageCode?.identifier == lang || $0.locale?.identifier == lang }
        if let option {
            await MainActor.run { item.select(option, in: group) }
        }
    }
}
