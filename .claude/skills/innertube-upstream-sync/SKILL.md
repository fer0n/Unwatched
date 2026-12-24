---
name: innertube-upstream-sync
description: Sync Unwatched's InnerTube layer (UnwatchedShared InnerTube/Core/) with its two upstreams, SmartTubeIOS (Swift code) and yt-dlp (which YouTube clients work), or change a mirrored file. Holds the last synced points, the file map, the adaptations to re-apply, and the post-sync checklist.
---

# InnerTube — upstream sync

`UnwatchedShared/UnwatchedShared/InnerTube/Core/` mirrors SmartTubeIOS. The player itself
(`Unwatched/Unwatched/InnerTube/`) is Unwatched's own; its design notes are in that folder's `CLAUDE.md`.

| Upstream | What it gives | Last synced |
|---|---|---|
| SmartTubeIOS (`../SmartTubeIOS`, `SmartTubeIOS/Sources/SmartTubeIOSCore/`) | Swift code: API, parsing, models | `6f46f10c` |
| yt-dlp (`github.com/yt-dlp/yt-dlp`) | Which clients still get stream URLs, and their versions | `2026.12.06` |

SmartTubeIOS plays YouTube in an embed web view on iOS since 2026-06 and treats its AVPlayer
pipeline as legacy, so it no longer tracks what native playback needs. yt-dlp is where YouTube
breakage gets worked around first. Unwatched's player mirrors neither; it took nothing from
SmartTube's player since the 2026-12 cleanup, which removed the WKWebView HLS extraction, the
HLS proxy loader and the EJS solver (YouTube's own page stopped returning HLS on 2026-12-10).

## SmartTubeIOS: how to upgrade

Upstream is swift-formatted since `a1dbf49` and Unwatched's copies are not, so diff by commit:

```bash
cd ../SmartTubeIOS && git pull
git log --oneline <last>..HEAD -- SmartTubeIOS/Sources/SmartTubeIOSCore/<file>.swift
git diff -w <last> HEAD -- <path>
```

Most commits are app-only; only the files below matter. Apply, re-apply the adaptations, work
through *After a sync*, bump the table above. Pre-format patches mostly apply with `patch` after
`sed 's/package /public /'`.

## yt-dlp: how to check

```bash
gh release list --repo yt-dlp/yt-dlp --limit 5
gh release view <tag> --repo yt-dlp/yt-dlp --json body --jq .body | grep -A12 '\*\*youtube\*\*'
gh api repos/yt-dlp/yt-dlp/contents/yt_dlp/extractor/youtube/_base.py --jq .content | base64 -d > <scratchpad>/_base.py
gh api repos/yt-dlp/yt-dlp/contents/yt_dlp/extractor/youtube/_video.py --jq .content | base64 -d | grep -n "_DEFAULT_.*CLIENTS"
```

- `INNERTUBE_CLIENTS` (`_base.py`) maps onto `InnerTubeClients.swift` (`clientName`, `clientVersion`,
  `userAgent`; `INNERTUBE_CONTEXT_CLIENT_NAME` is `nameID`) and the `*ClientContext` dicts in
  `InnerTubeAPI.swift`. The comments beside each client say what YouTube enforces on it (PO token,
  SABR-only, 403s).
- `_DEFAULT_JSLESS_CLIENTS` (`_video.py`) is the closest match to what Unwatched can use: it runs no
  JS challenges. A client yt-dlp promotes or drops belongs in, or out of, `primaryFetch` /
  `retryClients` (`AVPlayerViewModel+Loading.swift`) and `fetchAllClients` (`AVPlayerPrefetchManager.swift`),
  and the client lists in `TvStreamResolver.swift` and `WatchStreamResolver.swift`.
- Probe before shipping a client change: the native-player probe recipe is in memory (a throwaway
  `XCTestCase` running a client or `exhaustiveRetry` against recent video ids). That is how
  visionOS was found to be the only working client on 2026-12-11.

## `Core/` file map

| Upstream file | Unwatched file | Notes |
|---|---|---|
| `AppSubsystem.swift` | same | **Do not overwrite** — Unwatched's own |
| `CaptionTrack.swift`, `InnerTubeAPI+TextHelpers.swift`, `InnerTubeClients.swift`, `SearchFilter.swift`, `InnerTubeAPI+Networking.swift` | same | Drop-in (adaptations below) |
| `Video.swift` | `ITVideo.swift` | Renamed types, extra fields |
| `InnerTubeAPI.swift`, `InnerTubeAPI+Player.swift`, `InnerTubeModels.swift` | same | Adaptations below |
| `RetryWithBackoff.swift` | same | Logger is OSLog on `appSubsystem` |
| `QualityRecoveryPolicy.swift` | same | `quality`: `AppSettings.VideoQuality` → `Int` (0 = Auto) |
| `HLSManifestParser.swift` | same | **Partial**: only `filterHLSMasterManifest` + helpers (tvOS) |
| `InnerTubeAPI+Browse.swift`, `+VideoRenderers.swift` | `InnerTubeAPI+Search.swift` | **Not a mirror**: trimmed port of the search/lockup parsers; pull `videoRenderer`/`reelItemRenderer`/`lockupViewModel` fixes by hand |

Worth cherry-picking: `WatchtimeTracker.swift` (watch-history pings; needs the `ei`/`vm`/`of`
params from `PlaybackTrackingURLs` plus `lengthSeconds` since upstream PR #152).

## Adaptations (re-apply on every sync)

- **Global:** `package` → `public` (`\bpackage\s+(func|var|let|class|struct|enum|init|typealias)\b` →
  `public $1`); `Core/` is its own module. Public structs need public stored properties and
  memberwise inits; public methods need public parameter and result types.
- **`ITVideo.swift`:** types are `ITVideo`/`ITChapter` (SwiftData name clash). Keep
  `hasPortraitThumbnail`, `notInterestedToken`, `dontLikeToken`, `hideChannelToken`, `deArrowTitle`,
  `deArrowThumbnailTimestamp`, `localFileURL`/`isDownloaded`, `collaborators` + `ITCollaborator`
  (transient, not in `CodingKeys`), all `CodingKeys`, the thumbnail URL helpers, and the inlined
  `formattedDuration`.
- **`InnerTubeModels.swift`:** `PlayerInfo.originalAudioLanguage` (also in `applyingPoToken(_:)`);
  `APIError` cases `ageRestricted`, `botCheck(String)` and `removed`, with their `errorDescription`.
- **`InnerTubeAPI.swift`:** `handlePathUpdate` clears `visitorData` only when
  `availableInterfaces` or `gateways` changed; `NWPathMonitor` fires no-change updates every few
  seconds on some networks.
- **`InnerTubeAPI+Networking.swift`:** `seedVisionOSSession` sends `SOCS=CAI` as a `Cookie` header;
  the session has no cookie store and `HTTPCookieStorage.shared` is the web view's.
- **`InnerTubeAPI+Player.swift`**, in `parsePlayerInfo`:
  - `import NaturalLanguage` and the `originalAudioLanguage` detection; `ITVideo(` calls.
  - Unplayable block, in order: age gate → `ageRestricted`; "not a bot" → `botCheck(reason)` (per
    client, so `verdict(_:)` counts it instead of short-circuiting); then `signInRequired`.
  - `APIError.unavailable` carries `playabilityDetail` (interstitial description, else the error
    subreason) so the error screen says why; keyword checks still use `reason`. Any other
    `ERROR` throws `removed` (no page hand-off, offers to clear the video).
  - The log line prints `detail=`.
- **`HLSManifestParser.swift`:** `hlsMediaLineIsOriginalAudio` is internal (`hlsAudioPlaylistURL` in
  `InnerTube/HLS/` uses it).
- **`InnerTubeAPI+Search.swift`:** `parseSearchPage(from:)` is internal (the home feed in
  `InnerTube/HomeFeed/` reuses it). `parseLockupViewModel` reads the duration from the thumbnail
  badge, and tells views from date by content, not row: the date is the first part
  `parseRelativeDate` recognizes, views the first that is only a count (`lockupViewCount` in
  `InnerTube/Channel/`). Both renderer parsers end `ITVideo(…)` with `.withCollaborators(in:)`.
- **`InnerTubeAPI+TextHelpers.swift`:** `parseRelativeDate` accepts the short units
  `min|mo|h|d|w|y` ("2d ago").

## After a sync

1. New `APIError` cases → classify in `verdict(_:)` (`+Loading`), act on them in `+Fallback`.
2. New `PlayerInfo` fields → expose them in the player if they're user-facing.
3. New `InnerTubeAPI` player methods → probe them; a working one joins `retryClients`.
4. Format filtering/sorting changes → `rebuildCompositionForQuality` uses `PlayerInfo.formats` directly.
