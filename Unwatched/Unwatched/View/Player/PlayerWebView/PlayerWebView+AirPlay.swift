//
//  PlayerWebView+AirPlay.swift
//  Unwatched
//

#if os(iOS)
import UnwatchedShared
import WebKit

/// Media Source video can't be AirPlayed; without it YouTube uses HLS, which can.
extension PlayerWebView {
    static let hideMediaSourceScript = """
        for (const name of ['ManagedMediaSource', 'MediaSource', 'WebKitMediaSource']) {
            try {
                Object.defineProperty(window, name, { value: undefined, configurable: true, writable: true });
            } catch (e) {}
        }
        """

    /// The mobile page gets 360p and forbids AirPlay.
    static let airPlayUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    /// Dubbed streams list each language as plain variants. Null if not dubbed.
    static let pickLanguageScript = """
        function pickLanguage(manifest, bandwidth, prefersOriginal) {
            const lines = manifest.split('\\n');
            const streams = [];
            lines.forEach((line, i) => {
                const url = lines[i + 1]?.trim();
                if (!line.startsWith('#EXT-X-STREAM-INF:') || !url?.startsWith('https://')) return;
                streams.push({
                    url,
                    bitrate: Number(line.match(/[:,]BANDWIDTH=([0-9]+)/)?.[1] ?? 0),
                    isTagged: line.includes('YT-EXT-AUDIO-CONTENT-ID='),
                    isOriginal: decodeURIComponent(url).includes('acont=original')
                });
            });
            if (!streams.some(s => s.isTagged)) return null;
            const original = prefersOriginal ? streams.filter(s => s.isOriginal) : [];
            const defaultLanguage = streams.filter(s => !s.isTagged);
            const candidates = (original.length ? original : defaultLanguage).sort((a, b) => b.bitrate - a.bitrate);
            const fitting = candidates.find(s => !bandwidth || s.bitrate < bandwidth * 0.7);
            return (fitting ?? candidates.at(-1))?.url ?? null;
        }
        """

    /// Has to be a regular URL: the receiver loads it itself.
    static func languageScript(prefersOriginal: Bool) -> String {
        """
        (() => {
            \(pickLanguageScript)
            const src = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
            const pending = new WeakMap();
            async function findStream(url) {
                try {
                    const response = await fetch(url, { signal: AbortSignal.timeout(4000) });
                    const manifest = response.ok ? await response.text() : '';
                    const bandwidth = Number(new URL(url).searchParams.get('ibw'));
                    return pickLanguage(manifest, bandwidth, \(prefersOriginal)) ?? url;
                } catch (e) {
                    return url;
                }
            }
            Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                ...src,
                get() { return pending.get(this) ?? src.get.call(this); },
                set(value) {
                    const url = String(value);
                    pending.delete(this);
                    if (!url.includes('/hls_variant/')) {
                        src.set.call(this, value);
                        return;
                    }
                    pending.set(this, url);
                    findStream(url).then(stream => {
                        if (pending.get(this) !== url) return;
                        pending.delete(this);
                        // a new source pauses
                        const wasPlaying = !this.paused;
                        src.set.call(this, stream);
                        if (wasPlaying) this.play().catch(() => {});
                    });
                }
            });
        })();
        """
    }

    @MainActor
    static func prepareForAirPlay(_ webView: WKWebView) {
        webView.customUserAgent = airPlayUserAgent
        let prefersOriginal = Const.originalAudio.bool ?? true
        for source in [hideMediaSourceScript, languageScript(prefersOriginal: prefersOriginal)] {
            webView.configuration.userContentController.addUserScript(WKUserScript(
                source: source,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
        }
    }

    @MainActor
    static func isPreparedForAirPlay(_ webView: WKWebView) -> Bool {
        webView.customUserAgent == airPlayUserAgent
    }
}
#endif
