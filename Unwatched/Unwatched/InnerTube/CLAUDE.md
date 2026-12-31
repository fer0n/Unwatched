# InnerTube Layer — Maintenance Guide

Unwatched's native YouTube playback layer: AVPlayer over streams resolved through the InnerTube
API in `Core/` (mirrored from SmartTubeIOS). Used when the player type is Native, and as a
stand-in when the embedded player fails.

**Platforms:** iOS, visionOS and macOS all run this player. The two places platforms diverge
are `PlayerViewControllerRepresentable.swift` (a UIKit and an AppKit host over one shared
`PlayerLayerController`) and `PlayerAudioSession` in `AVPlayerViewModel.swift` (`AVAudioSession`
is unavailable on macOS). macOS also has no auto-PiP and never pauses a layer-attached player on
backgrounding, so the background-detach workaround is UIKit-only. Pinch-to-zoom is iOS-only —
`ZoomPanModifier` no-ops on visionOS and macOS.

**The API layer lives in the shared framework:**
`UnwatchedShared/UnwatchedShared/InnerTube/Core/`. The AVPlayer view models and the player UI
stay here in the app target, since they need the app's own types. tvOS drives `InnerTubeAPI`
directly (`Unwatched/tvOS/Player/TvStreamResolver.swift`); this split is what lets it.

---

## Design goals

**Keep `Core/` vanilla** (sourced from upstream; minimise diff so future merges are a straight
diff-and-apply):
- Don't add Unwatched-specific logic inside those files; put it in this folder.
- If an upstream file needs a small change, document it in the `innertube-upstream-sync` skill
  and in a comment at the change site.

**Keep the AVPlayer layer decoupled:**
- No AV-player-specific imports/logic outside `InnerTube/`.
- All interaction with the rest of the app goes through `PlayerManager` (shared
  singleton) and `VideoService`/SwiftData — not direct coupling to other views.
- Exception, both directions, for seamless player switching (see `PlayerSwitchManager`):
  `AVPlayerPrefetchManager.shared.warmUp` is called from `PlayerSwitchManager` to
  pre-build the *current* video before any `AVPlayerViewModel` exists — hence the
  singleton — and `AVPlayerViewModel`, `PlayerScrubberOverlay` and `BackgroundPlaybackManager`
  read `PlayerSwitchManager.shared` to tell a hand-over apart from a teardown.
- Pre-fetch, caching, and quality logic live inside `InnerTube/`; surrounding player
  UI only triggers them via `PlayerManager` state changes.

---

## Upstream sync

`Core/` mirrors SmartTubeIOS (`../SmartTubeIOS`); which clients to use follows yt-dlp. **Before
syncing, changing a mirrored file or changing the client list, load the `innertube-upstream-sync`
skill** — it has both upstreams, the file map, every adaptation and the post-sync checklist. The
adaptations that most often get lost in an edit:

- `package` is always `public` here — `Core/` is its own module and the app reads it across the
  boundary.
- `ITVideo`/`ITChapter`, never `Video`/`Chapter` (SwiftData name conflicts).
- Unwatched-only additions to preserve: `PlayerInfo.originalAudioLanguage` and its
  `NaturalLanguage` detection, `APIError.ageRestricted` and its check before `signInRequired`,
  the `SOCS=CAI` cookie as a header, internal `parseSearchPage`, lockup durations.

---

## Project notes

`Core/` is compiled into `UnwatchedShared` via its file-system-synchronized group, so new files
there need no project edits. Files added to `Unwatched/Unwatched/InnerTube/` still need explicit
references in `Unwatched.xcodeproj`.

`InnerTubeAPI+Metadata.swift` adds `fetchVideoMetadata(videoId:)` — a metadata-only
`/player` call that parses just `videoDetails` (description, channel id, channel title, `isLiveContent`), never
throws on unresolvable streams. Backfills what a video was added without (e.g. from search,
whose results carry no description, and whose Shorts carry no channel), and tells premieres
from streams for the live-stream filter: the channel Live tab lists both. `VideoMetadata.publishedDate`
is only filled from the WEB client (`fetchVideoInfo`), since the iOS response has no `microformat`. Kept out of `Core/` so
`InnerTubeAPI+Player.swift` stays vanilla.

`InnerTubeAPI+Search.swift`'s `fetchChannelAvatarURL(channelId:)` delegates to
`UnwatchedShared/UnwatchedShared/Service/ChannelAvatarService.swift` instead of making the
`browse` request itself — the Share Extension needs this same channel-avatar fetch (for its
channel-share preview) but can't import InnerTube, so the one request lives in the shared
package and both call into it. If it starts failing, update the embedded WEB client version
in `ChannelAvatarService.swift`, not here.

`Comments/` (UnwatchedShared) reads view, like and comment counts and the comments themselves from the
WEB `next` response, signed out. The same response has the auto chapters, so both go through
`VideoStatsService.watchPage`, which keeps the stats for a while. The number fields are unset for some videos; the texts aren't.

**visionOS client** (`fetchPlayerInfoVisionOS`, `InnerTubeClients.VisionOS`) — yt-dlp's
first-choice JS-less client, no PO token. Since 2026-12-10 YouTube sends every other client, its own
web page included, formats without URLs (`serverAbrStreamingUrl` only); visionOS still returns HLS
(18 of 18 videos that failed everywhere else, H.264 to 1080p, VP9 above). It goes first everywhere:
`primaryFetch`, `retryClients`, the prefetch, `backgroundQualityUpgrade`, and tvOS's
`TvStreamResolver.hdItem`, and the watch's `WatchStreamResolver`, which has no resource loader and plays the
master's audio playlist directly (`hlsAudioPlaylistURL`). iOS and tvOS rewrite the master through `HLSMasterLoader` (UnwatchedShared,
a custom-scheme resource loader). tvOS keeps `avc1` ≤ 1080p (`filterHLSMasterManifest`). iOS lets
AVPlayer pick the variants and adds an audio-only one (`addingAudioOnlyVariant`, via `HLSAsset.make`)
for the screen off. AVPlayer never picks it by itself (device log, 2026-12-11): in the background
without PiP, `updateVideoHidden` caps the peak bit rate just above it, which switches within a
second (device). An item installed while hidden starts on that variant and stays black when the cap is lifted, so
showing the video reloads an item with no `presentationSize` yet. YouTube's masters have no I-frame playlists, so `canPlayFastForward` is false and
rates above 2× freeze and end early: `updateSpeedCap` caps the rate at 2 (`PlayerManager.speedCap`), for podcast video whatever `canPlayFastForward` says. That variant must repeat the others' `SUBTITLES`
and `CLOSED-CAPTIONS`, or AVFoundation rejects the master (-12642). An AirPlay receiver can't load
the custom scheme: `HLSAsset.make` skips the rewrite while AirPlaying, and starting AirPlay reloads
the item (`reloadForAirPlay`). Code needing the real URL uses `HLSMasterLoader.streamURL`.

---

## Playback orchestration (`AVPlayerViewModel+Loading.swift`)

`fetchAndPlay` (podcasts aside):

1. **`primaryFetch`** — visionOS HLS, which plays in about a second. Any error goes on to step 2,
   whose `verdict(_:)` decides what it means.
2. **`exhaustiveRetry`** — 3 attempts; each fires the `retryClients` in parallel (`withTaskGroup`:
   VisionOS, TVEmbedded, iOS, Android, AndroidVR). HLS results play immediately as they arrive
   (first `.readyToPlay` wins via `attemptItem`); adaptive-only results queue by priority; muxed is
   the last resort, after which `backgroundQualityUpgrade` tries to swap up to HLS while playing.
   A bot check on visionOS ends it after one round: more requests only prolong the block.
   The prefetch asks visionOS alone, and the others once only if it has no HLS. MWEB and WebSafari were dropped in 2026-12: neither had
   a playable stream for any video probed.

Supporting pieces, all in `+Loading.swift`:
- **`attemptItem`** — replaces the item and awaits its first terminal status (8s
  until two attempts of a load timed out, then 18s); equivalent of upstream's `attemptURL`.
- Each fetch wrapped in **`retryWithBackoff`** (transient `URLError` survival).
- **`APIError.ipBlocked`** from iOS/Android short-circuits the whole loop.
  **`APIError.ageRestricted`** (see `verdict(_:)`) is recorded but does *not* cancel the group —
  TVEmbedded and AndroidVR can still serve an age gate — and is only acted on once every client
  has come back empty.
- **`+Fallback.swift`** holds what happens then: `handleScheduledVideo`, and `failPlayback`
  for every terminal failure (age gate, IP block, exhausted retries, unrecoverable item error),
  which hands off to the YouTube page instead of showing the error when the native player is
  only standing in for a failed embed (foreground only).
- **`YoutubeBlock.swift`** remembers a bot check or IP block for an hour on that network. Until then
  the prefetch pauses and nothing picks the native player automatically (`standInWithNativePlayer`,
  `applyTagPlayerType`); background playback still does, having no other player. A stream that plays clears it.
- **`handleItemFailure`** routes mid-playback `.failed` through
  **`qualityRecoveryAction`** (403/quality-cap/H.264 decode → re-`exhaustiveRetry`;
  else surface the error).

The loop started as a port of SmartTubeIOS's `exhaustiveRetry`, but upstream's iOS app plays in a
web view since 2026-06 and its AVPlayer pipeline is legacy: there is nothing to keep aligned with.
There is no WKWebView HLS extraction any more either (removed 2026-12: youtube.com's own player
response stopped carrying `hlsManifestUrl`).

---

## Podcast hand-overs

A downloaded episode has two players: its file in `podcastEngine`, its HLS video in `avPlayer`.
`isUsingPodcastEngine` says which has the transport; during a hand-over the other one runs too, silent.

- `+PodcastLeadIn.swift`: audio → video, also how a start works. The artwork layout stays until the video takes over.
- `+PodcastAudioSwitch.swift`: video → audio.
- `abandonPodcastSwitch()` ends either one; anything that takes over the players mid-switch has to call it.

Streamed-only episodes swap items in `avPlayer` instead, with a short gap.

---

## Key design constraints

- **`AVMutableComposition` vs HLS**: `preferredMaximumResolution` is silently ignored
  on composition items — always branch on `isUsingComposition` for quality changes.
- **VP9 exclusion**: filter `vp09` from every quality list/composition URL picker —
  causes decode failures on some Apple hardware.
- **`package` keyword**: never use it — write `public` instead (see *Upstream sync* above).
- **Module boundary**: `Core/` cannot see app types. Anything it would need from the app belongs
  in `UnwatchedShared` (as `ChannelAvatarService` already is), and app-side extensions of
  `InnerTubeAPI` can only touch its `public` members.
- **NaturalLanguage**: `originalAudioLanguage` detection is Unwatched-only.
