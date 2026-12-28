//
//  YouTubePlayerView.swift
//  Unwatched
//

import SwiftUI
import WebKit
import OSLog
import UnwatchedShared

// swiftlint:disable all

extension PlayerWebView {
    /// Everything that distinguishes the web player variants, all of it changeable while the page
    /// stays loaded — see `applyUIModeScript`.
    struct UIMode: Equatable {
        let blockOverlay: Bool
        let minimalPlayerUI: Bool
        let clickTogglesPlay: Bool

        @MainActor
        static func forSetting(_ setting: PlayerTypeSetting, embeddingDisabled: Bool) -> UIMode {
            let blockOverlay = setting.blocksOverlay(embeddingDisabled: embeddingDisabled)
            var clickTogglesPlay = false
            #if os(macOS)
            clickTogglesPlay = blockOverlay
            #endif
            return UIMode(
                blockOverlay: blockOverlay,
                minimalPlayerUI: setting.minimalPlayerUI || blockOverlay,
                clickTogglesPlay: clickTogglesPlay
            )
        }
    }

    struct InitScriptOptions {
        let playbackSpeed: Double
        let startAt: Double
        let requiresFetchingVideoData: Bool?
        let autoCaptionsOnSeekBack: Bool
        let isNonEmbedding: Bool
        let hijackFullscreenButton: Bool
        let blockResumeOnWake: Bool
        let fullscreenTitle: String
        let enableLogging: Bool
        let originalAudio: Bool
        let playbackId: String
        let seekSeconds: Double
        /// The old "Disable Captions" setting, carried over into YouTube's own preference once
        let migrateCaptionsOff: Bool
        let uiMode: UIMode
    }

    /// Registers a fresh playback id and collects everything the page needs to know at load time.
    @MainActor
    static func initScriptOptions(startAt: Double, uiMode: UIMode, player: PlayerManager) -> InitScriptOptions {
        #if os(macOS)
        let isMacOS = true
        #else
        let isMacOS = false
        #endif
        let playbackId = UUID().uuidString
        UserDefaults.standard.set(playbackId, forKey: Const.playbackId)

        return InitScriptOptions(
            playbackSpeed: player.playbackSpeed,
            startAt: startAt,
            requiresFetchingVideoData: player.requiresFetchingVideoData(),
            autoCaptionsOnSeekBack: UserDefaults.standard.bool(forKey: Const.autoCaptionsOnSeekBack),
            isNonEmbedding: player.embeddingDisabled,
            hijackFullscreenButton: isMacOS,
            blockResumeOnWake: isMacOS,
            fullscreenTitle: "\(String(localized: "toggleFullscreen")) (f)",
            enableLogging: UserDefaults.standard.bool(forKey: Const.enableLogging),
            originalAudio: Const.originalAudio.bool ?? true,
            playbackId: playbackId,
            seekSeconds: player.userSeekSeconds,
            migrateCaptionsOff: UserDefaults.standard.bool(forKey: Const.disableCaptions),
            uiMode: uiMode
        )
    }

    /// Pushes a changed `UIMode` into the already-loaded page.
    static func applyUIModeScript(_ mode: UIMode) -> String {
        """
        applyPlayerUIMode({
            blockOverlay: \(mode.blockOverlay),
            minimalPlayerUI: \(mode.minimalPlayerUI),
            clickTogglesPlay: \(mode.clickTogglesPlay)
        });
        """
    }

    static func jsString(_ value: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    static func initScript(_ options: InitScriptOptions) -> String {
        """
        var requiresFetchingVideoData = \(options.requiresFetchingVideoData == true);
        var playbackRate = \(options.playbackSpeed);
        var startAtTime = \(options.startAt);
        var autoCaptionsOnSeekBack = \(options.autoCaptionsOnSeekBack);
        const interceptKeys = \(PlayerShortcut.interceptKeysJS);
        const isNonEmbedding = \(options.isNonEmbedding);
        const hijackFullscreenButton = \(options.hijackFullscreenButton);
        const blockResumeOnWake = \(options.blockResumeOnWake);
        const fullscreenTitle = "\(options.fullscreenTitle)";
        const timerInterval = \(Const.elapsedTimeMonitorSeconds * 1000);
        const enableLogging = \(options.enableLogging);
        const originalAudio = \(options.originalAudio);
        const playbackId = "\(options.playbackId)";
        const seekSeconds = \(options.seekSeconds);

        // Player-variant flags, mutable so a switch can be applied to the running page.
        var blockOverlay = \(options.uiMode.blockOverlay);
        var minimalPlayerUI = \(options.uiMode.minimalPlayerUI);
        const migrateCaptionsOff = \(options.migrateCaptionsOff);
        var clickTogglesPlay = \(options.uiMode.clickTogglesPlay);
        var ownsPlaybackRate = blockOverlay;

        function applyPlayerUIMode(mode) {
            blockOverlay = mode.blockOverlay;
            minimalPlayerUI = mode.minimalPlayerUI;
            clickTogglesPlay = mode.clickTogglesPlay;
            ownsPlaybackRate = blockOverlay;
            styling();
            // the overlay may have been swapped out while it was hidden
            isOverlayHealthy();
            if (!blockOverlay && !minimalPlayerUI && video?.paused) {
                showOverlay();
            } else {
                hideOverlay();
            }
        }

        var video = null;
        var isSwiping = false;
        // set while WebPlayerWarmup runs this page off screen, so setupVideo doesn't unmute it
        var warmupMuted = false;

        let overlay = document.querySelector('#player-control-overlay');


        function sendMessage(topic, payload) {
            window.webkit.messageHandlers.iosListener.postMessage("" + topic + ";" + payload);
        }

        function sendError(error) {
            if (error && error.message) {
                sendMessage("error", error.message);
            } else {
                sendMessage("error", error);
            }
        }


        // Video setup
        findVideo();
        function findVideo() {
            try {
                video = document.querySelector('video');
                if (enableLogging) {
                    sendVideoState(video);
                }
                if (video) {
                    setupVideo();
                } else {
                    const observer = new MutationObserver(() => {
                        video = document.querySelector('video');
                        if (enableLogging) {
                            sendVideoState(video, "videoMutation");
                        }
                        if (video) {
                            observer.disconnect();
                            setupVideo();
                        }
                    });
                    observer.observe(document.body, { childList: true, subtree: true });
                }
            } catch (error) {
                sendError(error);
            }
        }
        // Single point that applies our intended rate to the element. defaultPlaybackRate is
        // the value the element resets to whenever new media loads (YouTube rebuilds its
        // MediaSource on resume from background), so keeping it in sync means a reload lands
        // on the user's chosen speed instead of falling back to 1.0.
        function applyPlaybackRate(v = video) {
            if (!v) { return; }
            v.defaultPlaybackRate = playbackRate;
            v.playbackRate = playbackRate;
        }
        function setupVideo() {
            window.pendingSeekTarget = null;
            addVideoListeners();
            observeCaptions();
            applyPlaybackRate();
            video.muted = warmupMuted;
            handleFullscreenButton();
        }
        function repairVideo(message = "") {
            video = document.querySelector('video');
            sendVideoState(video, "repairedVideo " + message);
            setupVideo();
        }

        // Overlay control
        let overlayHideTimer = null;
        let lastTapDate = null;
        let consecutiveSingleTaps = 0;
        let allowFadeinChanges = false;
        let overlayIntendedVisible = false;

        setupOverlay();
        if (minimalPlayerUI) {
            hideOverlay();
        }

        // Watch for the overlay element being replaced during initial load.
        // Disconnects after 5s — replacements happen early (triggered by setting currentTime).
        if (overlay?.parentElement) {
            const overlayReplaceObserver = new MutationObserver(() => {
                const found = document.querySelector('#player-control-overlay');
                if (found && found !== overlay) {
                    overlay = found;
                    restoreOverlayState();
                }
            });
            overlayReplaceObserver.observe(overlay.parentElement, { childList: true });
            setTimeout(() => overlayReplaceObserver.disconnect(), 5000);
        }

        document.addEventListener('pointerup', function(event) {
            if (event.pointerType !== 'mouse') return;
            if (isVideoElement(event)) {
                handleOverlayTap();
            }
        }, { passive: true });

        // With the overlay blocked there is nothing left for a click to reveal, so it plays and
        // pauses instead. Deliberately not gated on isVideoElement: the hidden overlay changes
        // which element ends up under the cursor. A double click still reaches the fullscreen
        // handler, the two toggles cancelling each other out.
        document.addEventListener('pointerup', function(event) {
            if (!clickTogglesPlay) return;
            if (event.pointerType !== 'mouse') return;
            if (!video) return;
            if (event.target?.closest?.('a, button, [role="button"], .ytp-button')) return;
            togglePlay();
            sendMessage("centerTouch", video.paused ? "play" : "pause");
        }, { passive: true });
        document.addEventListener('pointermove', function(event) {
            if (event.pointerType !== 'mouse') return;
            if (isVideoElement(event)) {
                showOverlay();
                debouncedHideOverlay();
            }
        }, { passive: true });
        document.addEventListener('pointerleave', function(event) {
            if (event.pointerType !== 'mouse') return;
            hideOverlay();
        }, { passive: true });

        function restoreOverlayState() {
            setupOverlay();
            if (overlayIntendedVisible) {
                showOverlay();
            } else {
                hideOverlay();
            }
        }
        function isOverlayHealthy() {
            if (document.contains(overlay)) {
                return true;
            }
            overlay = document.querySelector('#player-control-overlay');
            if (!overlay) {
                return false;
            }
            restoreOverlayState();
            return true;
        }
        function overlayIsVisible() {
            return overlay?.classList?.contains("fadein");
        }
        function overlayHealthCheckPolling() {
            setTimeout(isOverlayHealthy, 1000);
            setTimeout(isOverlayHealthy, 3000);
            setTimeout(isOverlayHealthy, 8000);
        }

        function toggleOverlay() {
            if (overlay) {
                if (overlayIsVisible()) {
                    hideOverlay();
                } else {
                    showOverlay();
                }
            }
        }

        function debouncedHideOverlay(duration = \(Const.controlsAutoHideDebounce * 1000)) {
            if (!overlayIsVisible()) return;
            clearTimeout(overlayHideTimer);
            overlayHideTimer = setTimeout(() => {
                const element = document.querySelector('yt-bigboard');
                const isScrubbing = element.children.length > 0;
                if (!isScrubbing && !video.paused) {
                    hideOverlay();
                }
            }, duration);
        }

        function setupOverlay() {
            if (!overlay) return;
            // Override setAttribute to block fadein changes (except when we allow it)
            const originalSetAttribute = overlay.setAttribute;
            overlay.setAttribute = function(name, value) {
                if (name === 'class' && !allowFadeinChanges) {
                    const currentClasses = overlay.className.split(' ');
                    const newClasses = value.split(' ');

                    const currentHasFadein = currentClasses.includes('fadein');
                    const newHasFadein = newClasses.includes('fadein');

                if (currentHasFadein !== newHasFadein) {
                        return;
                    }
                }
                return originalSetAttribute.call(this, name, value);
            };
            // Block classList methods for fadein (except when we allow it)
            ['add', 'remove', 'toggle'].forEach(method => {
                const original = overlay.classList[method];
                overlay.classList[method] = function(...args) {
                if (args.includes('fadein') && !allowFadeinChanges) {
                    return;
                }
                return original.apply(this, args);
                };
            });
        }

        function showOverlay() {
            overlayIntendedVisible = true;
            if (!overlay || overlayIsVisible()) return;
            allowFadeinChanges = true;
            overlay.classList.add('fadein');
            allowFadeinChanges = false;
            sendMessage('overlay', 'show');
             if (!video.paused) {
                debouncedHideOverlay();
             }
        };

        function hideOverlay() {
            overlayIntendedVisible = false;
            const isHealthy = isOverlayHealthy();
            if (!isHealthy || !overlayIsVisible()) return;
            allowFadeinChanges = true;
            overlay.classList.remove('fadein');
            allowFadeinChanges = false;
            sendMessage('overlay', 'hide');
            clearTimeout(overlayHideTimer);
        };


        function shouldInterceptKeys(event) {
            if (event.target.tagName === 'INPUT' || event.target.tagName === 'TEXTAREA') {
                return false;
            }

            const currentModifiers = [];
            if (event.metaKey) currentModifiers.push('Meta');
            if (event.shiftKey) currentModifiers.push('Shift');
            if (event.ctrlKey) currentModifiers.push('Control');
            if (event.altKey) currentModifiers.push('Alt');

            const key = event.key.toLowerCase?.() || event.key;
            return interceptKeys.some(combo =>
                combo.key === key &&
                combo.modifiers.length === currentModifiers.length &&
                combo.modifiers.every(mod => currentModifiers.includes(mod))
            );
        }
        document.addEventListener('keyup', function(event) {
            if (shouldInterceptKeys(event)) {
                event.stopPropagation();
                event.preventDefault();
            }
        }, true);
        document.addEventListener('keydown', function(event) {
            if (shouldInterceptKeys(event)) {
                event.stopPropagation();
                event.preventDefault();
                const payload = `${event.key}|${event.metaKey}|${event.ctrlKey}|${event.altKey}|${event.shiftKey}`;
                sendMessage('keyboardEvent', payload);
            }
        }, true);


        // Check video state
        function sendVideoState(v, message = "checkVideoState") {
            let info = {
                containsOverlay: document.contains(overlay),
                overlayVisible: overlayIsVisible(),
                inDom: document.contains(v),
                sameVideo: video === v,
                video: !!v,
                readyState: v?.readyState,
                networkState: v?.networkState,
                paused: v?.paused,
                ended: v?.ended,
                currentTime: v?.currentTime,
                duration: v?.duration,
                videoWidth: v?.videoWidth,
                videoHeight: v?.videoHeight,
                src: v?.src,
                className: v?.className,
                id: v?.id
            };
            sendMessage(message, JSON.stringify(info));
        }

        if (enableLogging) {
            function checkVideoState() {
                const videos = document.querySelectorAll('video');
                sendMessage('videoCount', videos.length);

                videos.forEach((v, index) => {
                    sendVideoState(v, `checkVideoState ${index}`);
                });
            }
            checkVideoState();
            setInterval(checkVideoState, 3000);
        }

        function onVideoSeeked() {
            // Once the player has caught up to the latest requested target, drop it so
            // later isolated seeks measure from the real (now current) playback time.
            if (window.pendingSeekTarget != null && Math.abs(video.currentTime - window.pendingSeekTarget) < 0.5) {
                window.pendingSeekTarget = null;
            }
            debouncedHideOverlay(1000);
        }
        function onVideoRatechange() {
            if (Math.abs(video.playbackRate - playbackRate) <= 0.01) {
                return;
            }
            if (ownsPlaybackRate) {
                // YouTube snapped the rate back to its internal value (e.g. on resume).
                // Re-assert ours instead of reporting the spurious reset, which would
                // otherwise clobber the user's stored speed.
                applyPlaybackRate();
                return;
            }
            sendMessage('playbackRate', video.playbackRate);
        }
        function addVideoListeners() {
            // setupVideo()/repairVideo() can run more than once on the same element, so remove
            // before adding to keep this idempotent — otherwise the handlers stack up and we
            // post duplicate messages to native. Named handlers make removeEventListener work;
            // removing one that was never added is a harmless no-op.
            video.removeEventListener('seeked', onVideoSeeked);
            video.addEventListener('seeked', onVideoSeeked);
            video.removeEventListener('ratechange', onVideoRatechange);
            video.addEventListener('ratechange', onVideoRatechange);
        }
        var blockMediaSessionPlay = false;
        if (blockResumeOnWake && navigator.mediaSession) {
            const setActionHandler = navigator.mediaSession.setActionHandler.bind(navigator.mediaSession);
            navigator.mediaSession.setActionHandler = (action, handler) => {
                if (action !== 'play' || !handler) {
                    return setActionHandler(action, handler);
                }
                return setActionHandler(action, (details) => {
                    if (!blockMediaSessionPlay) {
                        handler(details);
                    }
                });
            };
        }
        var ignoreNudgePause = false;
        document.addEventListener('play', (e) => {
            if (e.target.tagName === 'VIDEO') {
                ignoreNudgePause = false;
                startTimer();
                sendMessage("play");
            }
            hideOverlay();
        }, { passive: true, capture: true });
        document.addEventListener('playing', (e) => {
            if (e.target.tagName !== 'VIDEO') return;
            const report = () => {
                clearTimeout(timeout);
                sendMessage("firstFrame");
            };
            // AirPlay and PiP may never call back
            const timeout = setTimeout(report, 1000);
            e.target.requestVideoFrameCallback?.(report);
        }, { passive: true, capture: true });
        document.addEventListener('pause', (e) => {
            if (e.target.tagName === 'VIDEO') {
                stopTimer();
                if (ignoreNudgePause) {
                    ignoreNudgePause = false;
                    return;
                }
                const url = window.location.href;
                const time = knownTime(e.target);
                const payload = `${time},${playbackId},${url}`;
                sendMessage("pause", payload);
            }
        }, { passive: true, capture: true });
        document.addEventListener('ended', (e) => {
            if (e.target.tagName === 'VIDEO') {
                sendMessage("ended", window.location.href);
            }
        }, { passive: true, capture: true });

        // meta data
        if (requiresFetchingVideoData) {
            fetchVideoData();
        }
        function fetchVideoData() {
            const img = document.querySelector('.ytmVideoCoverThumbnail')?.style?.backgroundImage;
            const thumbnailUrl = img ? img.slice(5, -2) : '';

            const channelLink = document.querySelector('.ytmVideoInfoChannelTitle');
            let channelId = null;
            if (channelLink) {
                const href = channelLink.getAttribute('href');
                if (href && href.startsWith('/channel/')) {
                    channelId = href.split('/')[2];
                }
            }

            const channelTitle = document.querySelector(".ytmVideoInfoChannelTitle .ytmVideoInfoLink")?.innerText;

            let title = document.title?.replace(/- YouTube$/, '').trim();

            const data = { thumbnailUrl, channelId, channelTitle, title };
            sendMessage('videoData', JSON.stringify(data));
        }

        document.addEventListener('loadedmetadata', (e) => {
            if (e.target.tagName === 'VIDEO') {
                const duration = e.target.duration;
                sendMessage("duration", duration.toString());
                e.target.currentTime = startAtTime;
                handleAudioTrack();
                hideOverlay();

                // setting video time so early breaks the overlay reference
                overlayHealthCheckPolling();
            }
        }, { capture: true, once: true, passive: true });
        function reportAspectRatio(v) {
            // both are 0 while there's no video track, which would send "NaN"
            if (!(v.videoWidth > 0 && v.videoHeight > 0)) return false;
            sendMessage("aspectRatio", `${v.videoWidth/v.videoHeight}`);
            return true;
        }
        // The app forgets what the page reported once another video was up
        function resumePage(startAt) {
            startAtTime = startAt;
            lastCaptionsReport = null;
            reportCaptions();
            if (!video || video.readyState === 0) return;
            reportAspectRatio(video);
            handleAudioTrack();
            if (video.readyState >= 3) sendMessage("pip", "canplay");
            if (Math.abs(video.currentTime - startAt) > 0.5) video.currentTime = startAt;
        }
        document.addEventListener('loadeddata', (e) => {
            if (e.target.tagName === 'VIDEO' && reportAspectRatio(e.target)) {
                // YouTube swaps the MediaSource on resume from background, reloading the media
                // and resetting the rate to 1.0 without firing a ratechange we observe — which
                // silently loses the user's speed. Re-assert it on every load.
                applyPlaybackRate(e.target);
            }
        }, { passive: true, capture: true });


        // Audio Tracks
        const ORIGINAL_TRANSLATIONS = [
            "original", // English (en)
            "оригинал", // Russian (ru_RU)
            "オリジナル", // Japanese (ja_JP)
            "原始", // Chinese Simplified (zh_CN)
            "원본", // Korean (ko_KR)
            "origineel", // Dutch (nl_NL)
            "original", // Spanish (es_ES) / Portuguese (pt_BR)
            "originale", // Italian (it_IT) / French (fr_FR)
            "original", // German (de_DE)
            "oryginał", // Polish (pl_PL)
            "původní", // Czech (cs_CZ)
            "αρχικό", // Greek (el_GR)
            "orijinal", // Turkish (tr_TR)
            "原創", // Traditional Chinese (zh_TW)
            "gốc", // Vietnamese (vi_VN)
            "asli", // Indonesian (id_ID)
            "מקורי", // Hebrew (he_IL)
            "أصلي", // Arabic (ar_EG)
            "मूल", // Hindi (hi_IN)
            "मूळ", // Marathi (mr_IN)
            "ਪ੍ਰਮਾਣਿਕ", // Punjabi (pa_IN)
            "అసలు", // Telugu (te_IN)
            "மூலம்", // Tamil (ta_IN)
            "মূল", // Bengali (bn_BD)
            "അസലി", // Malayalam (ml_IN)
            "ต้นฉบับ", // Thai (th_TH)
        ];

        function getOriginalTrack(tracks) {
            if (!tracks || !Array.isArray(tracks)) {
                return null;
            }
            let languageFieldName = null;
            for (const track of tracks) {
                if (!track || typeof track !== "object") {
                    continue;
                }
                for (const [fieldName, field] of Object.entries(track)) {
                    if (field && typeof field === "object" && field.name) {
                        languageFieldName = fieldName;
                        break;
                    }
                }
                if (languageFieldName) {
                    break;
                }
            }
            if (!languageFieldName) {
                return;
            }
            for (const track of tracks) {
                if (!track || !track[languageFieldName] || !track[languageFieldName].name) {
                    continue;
                }
                const trackName = track[languageFieldName].name.toLowerCase();
                for (const originalWord of ORIGINAL_TRANSLATIONS) {
                    if (trackName.includes(originalWord.toLowerCase())) {
                        // sendMessage(`setting original audio track as ${trackName} with id ${track.id}`);
                        return track;
                    }
                }
            }
            sendError("No original audio track found");
        }

        async function handleAudioTrack() {
            const player = document.getElementById("movie_player");
            const tracks = player.getAvailableAudioTracks();
            const currentTrack = player.getAudioTrack();
            const captionTrack = getCaptionTrack(currentTrack);
            const transcriptUrl = captionTrack?.url;
            sendMessage("transcriptUrl", transcriptUrl ?? "");

            if (!originalAudio) {
                return;
            }

            if (!tracks || !currentTrack) {
                return;
            }
            const originalTrack = getOriginalTrack(tracks);
            if (originalTrack) {
                if (`${originalTrack}` === `${currentTrack}`) {
                    return;
                }
                const isAudioTrackSet = await player.setAudioTrack(originalTrack);
                if (isAudioTrackSet && enableLogging) {
                    sendMessage('originalAudioTrack', originalTrack.name);
                }
            }
        }

        function getCaptionTrack(currentTrack) {
            if (!currentTrack?.captionTracks) {
                return null;
            }
            let currentLocale = Object.values(currentTrack || {})
                .find(value => value?.languageCode)
                ?.languageCode;
            if (!currentLocale) {
                currentLocale = navigator.language?.split('-')?.[0] ?? "en";
            }
            const tracks = currentTrack.captionTracks?.filter(track => track.languageCode === currentLocale);
            if (tracks.length === 0) {
                return currentTrack.captionTracks[0];
            } else if (tracks.length === 1) {
                return tracks[0];
            } else {
                const nonAutoTracks = tracks.filter(track => !track.vssId.startsWith('a.'));
                if (nonAutoTracks.length > 0) {
                    return nonAutoTracks[0];
                } else {
                    return nonAutoTracks[0];
                }
            }
        }


        // Pip
        document.addEventListener("canplay", (e) => {
            if (e.target.tagName === 'VIDEO') {
                sendMessage("pip", "canplay");

                e.target.addEventListener('webkitpresentationmodechanged', (e) => {
                    e.stopPropagation()
                }, true)
            }
        }, { capture: true, once: true, passive: true });
        document.addEventListener("enterpictureinpicture", (e) => {
            if (e.target.tagName === 'VIDEO') {
                sendMessage("pip", "enter");
            }
        }, { passive: true, capture: true });
        document.addEventListener("leavepictureinpicture", (e) => {
            if (e.target.tagName === 'VIDEO') {
                sendMessage("pip", "exit");
            }
        }, { passive: true, capture: true });

        // Captions follow YouTube's saved preference (localStorage); the app keeps no copy.
        // The CC button fires no player event, so its save is the one sign of a tap.
        const captionPersistenceKey = 'yt-player-caption-persistence';
        const captionPreferenceLifetimeMs = 3122064000000;
        const captionReportDelayMs = 500;
        const captionSaveDelayMs = 1500;
        const captionStorageSetItem = Storage.prototype.setItem;
        var ignoreCaptionSavesUntil = 0;
        var captionsChangedByUser = false;
        Storage.prototype.setItem = function(key, value) {
            if (key === captionPersistenceKey) {
                if (Date.now() < ignoreCaptionSavesUntil) return;
                captionsChangedByUser = true;
            }
            const result = captionStorageSetItem.call(this, key, value);
            if (String(key).startsWith('yt-player-caption')) reportCaptionsSoon();
            return result;
        };
        function saveCaptionsOff() {
            const now = Date.now();
            const value = JSON.stringify({ data: 'false', expiration: now + captionPreferenceLifetimeMs, creation: now });
            captionStorageSetItem.call(localStorage, captionPersistenceKey, value);
        }
        if (migrateCaptionsOff) {
            saveCaptionsOff();
        }

        // the captions module loads after playback starts; onApiChange reports it then.
        // Its tracklist can stay empty: asr-only videos list none.
        function hasCaptionsModule(ytPlayer) {
            return ytPlayer?.getOptions?.()?.includes('captions') ?? false;
        }
        function captionTracks(ytPlayer) {
            const tracks = ytPlayer?.getOption?.('captions', 'tracklist') || [];
            const manualFirst = [...tracks].sort((a, b) => (a.kind === 'asr') - (b.kind === 'asr'));
            return manualFirst.filter((t, i) => manualFirst.findIndex(o => o.languageCode === t.languageCode) === i);
        }
        function currentCaptionLanguage(ytPlayer) {
            return ytPlayer.isSubtitlesOn() ? ytPlayer.getOption('captions', 'track')?.languageCode ?? null : null;
        }
        function userChangesCaptions() {
            ignoreCaptionSavesUntil = 0;
            captionsChangedByUser = true;
        }
        // '' turns captions off; a code shows that track, or YouTube's pick where the video lacks it
        function setCaptions(code) {
            const ytPlayer = document.getElementById('movie_player');
            if (!hasCaptionsModule(ytPlayer)) return;
            userChangesCaptions();
            if (!code) {
                if (ytPlayer.isSubtitlesOn()) ytPlayer.toggleSubtitles();
            } else {
                if (!ytPlayer.isSubtitlesOn()) ytPlayer.toggleSubtitles();
                if (captionTracks(ytPlayer).some(t => t.languageCode === code)) {
                    ytPlayer.setOption('captions', 'track', { languageCode: code });
                }
            }
            reportCaptionsSoon();
        }
        function toggleCaptions() {
            const ytPlayer = document.getElementById('movie_player');
            if (!hasCaptionsModule(ytPlayer)) return;
            userChangesCaptions();
            ytPlayer.toggleSubtitles();
            reportCaptionsSoon();
        }
        // the tracklist leaves out the auto-generated track; the player response has it
        function spokenCaptionLanguage(ytPlayer) {
            const renderer = ytPlayer?.getPlayerResponse?.()?.captions?.playerCaptionsTracklistRenderer;
            const all = renderer?.captionTracks || [];
            const asr = all.find(t => t.kind === 'asr');
            if (asr) return asr.languageCode;
            const audio = renderer?.audioTracks?.[renderer?.defaultAudioTrackIndex ?? 0];
            return all[audio?.defaultCaptionTrackIndex]?.languageCode ?? null;
        }
        var lastCaptionsReport = null;
        function reportCaptions() {
            const ytPlayer = document.getElementById('movie_player');
            if (!hasCaptionsModule(ytPlayer)) return;
            const tracks = captionTracks(ytPlayer).map(t => ({ code: t.languageCode, name: t.displayName }));
            const report = JSON.stringify({
                tracks,
                selected: currentCaptionLanguage(ytPlayer),
                spokenLanguage: spokenCaptionLanguage(ytPlayer)
            });
            if (report === lastCaptionsReport) return;
            lastCaptionsReport = report;
            sendMessage("captions", report);
        }
        var captionReportTimer = null;
        function reportCaptionsSoon() {
            clearTimeout(captionReportTimer);
            captionReportTimer = setTimeout(reportCaptions, captionReportDelayMs);
        }
        var migratedCaptionsOff = false;
        function observeCaptions() {
            const ytPlayer = document.getElementById('movie_player');
            if (!ytPlayer?.addEventListener || ytPlayer.unwatchedObservesCaptions) return;
            ytPlayer.unwatchedObservesCaptions = true;
            ytPlayer.addEventListener('onApiChange', () => {
                // the player may have read the preference before the migration wrote it
                if (migrateCaptionsOff && !migratedCaptionsOff && hasCaptionsModule(ytPlayer)) {
                    migratedCaptionsOff = true;
                    setCaptions('');
                    sendMessage("captionsMigrated", "");
                }
                reportCaptions();
            });
        }

        // Auto captions on seek back. Turned on and off without touching the saved preference, so
        // closing the player mid-way can't leave them saved as on.
        function withoutSavingCaptions(change) {
            ignoreCaptionSavesUntil = Date.now() + captionSaveDelayMs;
            change();
        }
        function captionsSavedOn() {
            try {
                return JSON.parse(localStorage.getItem(captionPersistenceKey))?.data === 'true';
            } catch {
                return false;
            }
        }
        var captionRestoreTimer = null;
        function showCaptionsTemporarily(durationSeconds) {
            if (!autoCaptionsOnSeekBack) return;
            const ytPlayer = document.getElementById('movie_player');
            if (!hasCaptionsModule(ytPlayer)) return;
            if (ytPlayer.isSubtitlesOn() && captionRestoreTimer === null) return;
            clearTimeout(captionRestoreTimer);
            if (!ytPlayer.isSubtitlesOn()) {
                captionsChangedByUser = false;
                withoutSavingCaptions(() => ytPlayer.toggleSubtitles());
            }
            captionRestoreTimer = setTimeout(() => {
                captionRestoreTimer = null;
                const keptOn = captionsChangedByUser && captionsSavedOn();
                if (ytPlayer.isSubtitlesOn() && !keptOn) {
                    withoutSavingCaptions(() => ytPlayer.toggleSubtitles());
                }
            }, durationSeconds * 1000);
        }

        // styling
        var variantStyle = null;
        styling()
        function styling() {
            if (!variantStyle) {
                variantStyle = document.createElement('style');
                document.head.appendChild(variantStyle);
            }
            variantStyle.textContent = `
                * {
                    cursor: default !important;
                }
                .branding-img {
                    display: none !important;
                }
                @media (max-width: 200px) {
                    #player-control-overlay, .ytmCuedOverlayPlayButton, .ytmCuedOverlayGradient {
                        display: none !important;
                    }
                }
                ${blockOverlay ? `
                    #player-control-overlay {
                        display: none !important;
                    }
                ` : ''}
                ${!isNonEmbedding ? `
                    .ytChapteredProgressBarChapteredPlayerBarChapterSeen,
                    .ytChapteredProgressBarChapteredPlayerBarFill,
                    .ytProgressBarLineProgressBarPlayed {
                        background: #ddd !important;
                    }
                    .ytChapteredProgressBarChapteredPlayerBarChapterSeen,
                    .ytProgressBarPlayheadProgressBarPlayheadDot {
                            background: #fff !important;
                    }
                    ` : ''}
                ${autoCaptionsOnSeekBack || minimalPlayerUI ? `
                    #toasts, .ytp-caption-window-top {
                        display: none !important;
                    }
                    ` : ''}
                ${minimalPlayerUI ? `
                    .ytmVideoInfoVideoDetailsContainer,
                    .fullscreen-watch-next-entrypoint-wrapper, .endscreen-replay-button,
                    .player-control-play-pause-icon, .player-controls-spinner,
                    .fullscreen-recommendations-wrapper, .ytmPaidContentOverlayHost, .ytdVolumeControlsHost,
                    .ytmEmbedsInfoPanelRendererButton, .ytmEmbedsInfoPanelRendererHost, .ytmMuteButtonButton, yt-mute-toggle-button, embedded-player-video-details,
                    .ytmCuedOverlayGradient {
                        display: none !important;
                    }
                    .ytmSlimMetadataButtonRendererHost:has(.icon-add_to_watch_later) {
                        display: none !important;
                    }
                    .player-settings-icon, .ytmClosedCaptioningButtonHost {
                        background: radial-gradient(circle, rgba(0, 0, 0, 0.18) 52%, transparent 0%) !important;
                    }
                    #player-control-overlay.fadein .player-controls-background {
                        background: linear-gradient(
                            to bottom,
                            transparent,
                            transparent calc(100% - 145px),
                            rgba(0, 0, 0, 0.6) calc(100% - 20px)
                        ) !important;
                    }
                    ` : ''}
                `;
        }


        // handleFullscreenButton
        function handleFullscreenButton() {
            if (!hijackFullscreenButton) {
                return
            }
            let fullscreenButton = document.querySelector('.fullscreen-icon');
            if (fullscreenButton) {
                fullscreenButton.style.opacity = 1;
                fullscreenButton.disabled = false;
                fullscreenButton.title = fullscreenTitle;
                fullscreenButton.addEventListener('click', function(event) {
                    event.stopPropagation();
                    event.preventDefault();
                    sendMessage("fullscreen");
                }, true);
            }

            // Listen for double click and send fullscreen message
            let clickTimeout;
            let clickCount = 0;
            let pendingClick = null;

            document.addEventListener('click', function(event) {
                if (isVideoElement(event)) {
                    if (event.isReTriggering) {
                        return;
                    }
                    event.stopPropagation();
                    event.preventDefault();
                    if (pendingClick) {
                        clearTimeout(clickTimeout);
                        pendingClick = null;
                        sendMessage("fullscreen");
                    } else {
                        pendingClick = event;
                        clickTimeout = setTimeout(function() {
                            const newEvent = new event.constructor('click', event);
                            newEvent.isReTriggering = true;
                            pendingClick.target.dispatchEvent(newEvent);
                            pendingClick = null;
                        }, 200);
                    }
                }
            }, true);
        }


        // elapsed time
        var timer;
        // a 0 before media arrives would overwrite the saved position
        function knownTime(v) {
            const hasTime = v.readyState > 1 || (v.readyState === 1 && v.currentTime > 0);
            return hasTime ? v.currentTime : null;
        }
        function startTimer() {
            clearInterval(timer);
            timer = setInterval(function() {
                const time = video ? knownTime(video) : null;
                sendMessage("currentTime", time);
                if (!video || !document.contains(video)) {
                    repairVideo("startTimer");
                }
            }, timerInterval);
        }
        function stopTimer() {
            clearInterval(timer);
        }


        // swipe left/right
        var touchStartX;
        var touchStartY;
        var isPinching = false;

        function handleSwipe(event) {
            const touchEndX = event.changedTouches[0].clientX;
            const touchEndY = event.changedTouches[0].clientY;

            const deltaX = touchEndX - touchStartX;
            const deltaY = touchEndY - touchStartY;

            if (Math.abs(deltaX) > Math.abs(deltaY)) {
                if (deltaX > 50) {
                    sendMessage("swipe", "right");
                    isSwiping = true;
                } else if (deltaX < -50) {
                    sendMessage("swipe", "left");
                    isSwiping = true;
                }
            } else {
                if (deltaY > 50) {
                    sendMessage("swipe", "down");
                    isSwiping = true;
                } else if (deltaY < -50) {
                    sendMessage("swipe", "up");
                    isSwiping = true;
                }
            }
        }


        // long press & swipe
        const touchCountsAsLongPress = 300
        var touchStartTime;
        var touchTimeout;
        var centerTouch = false;
        var longTouchSent = false;
        var touchStartEvent;

        function isVideoElement(event) {
            return event.target.matches('video')
                || event.target.matches('.player-controls-background')
                || event.target.matches('.fullscreen-action-menu')
                || event.target.matches('.ytmVideoInfoHost')
                || event.target.matches('.ytwPlayerMiddleControlsHost')
                || event.target.matches('.player-controls-bottom')
                || event.target.matches('.ytmCuedOverlayHost')
        }

        function addTouchEventListener(eventType, handler) {
            window.addEventListener(eventType, event => {
                if (isVideoElement(event)) {
                    handler(event);
                }
            }, { passive: eventType === 'touchmove', capture: true });
        }

        addTouchEventListener('touchstart', event => {
            if (event.isReTriggering) {
                return;
            }
            touchStartEvent = event;
            event.stopPropagation();
            if (blockOverlay) {
                event.preventDefault();
            }
            handleTouchStart(event);
        });

        addTouchEventListener('touchmove', event => {
            if (!isPinching) {
                event.stopPropagation();
                if (blockOverlay) {
                    event.preventDefault();
                }
                handleTouchMove(event);
            }
        });

        addTouchEventListener('touchend', event => {
            if (!event.isReTriggering) {
                event.stopPropagation();
                if (blockOverlay) {
                    event.preventDefault();
                }
                handleTouchEnd(event);
            }
        });

        addTouchEventListener('touchcancel', event => {
            if (!event.isReTriggering) {
                handleTouchEnd(event);
                event.stopPropagation();
                if (blockOverlay) {
                    event.preventDefault();
                }
            }
        });

        function togglePlay() {
            if (video.paused) {
                play();
            } else {
                video.pause();
            }
        }

        function play() {
            video.play()
                .catch(error => {
                    sendError(error);
                    repairVideo("play");
                });
            hideOverlay();
        }

        function endLongTouch() {
            clearTimeout(touchTimeout);
            if (longTouchSent) {
                longTouchSent = false;
                sendMessage("longTouchEnd");
            }
        }

        function handleTouchStart(event) {
            endLongTouch();
            isPinching = event.touches.length > 1;
            isSwiping = false;
            centerTouch = false;
            if (isPinching) {
                return;
            }
            touchStartTime = Date.now();
            touchStartX = event.touches[0].clientX;
            touchStartY = event.touches[0].clientY;

            const screenWidth = window.innerWidth;
            const screenHeight = window.innerHeight;
            const touch = event.touches[0];

            const maxTouchSize = Math.min(100, screenWidth * 0.15);
            const isHorizontalCenter = Math.abs(touch.clientX - screenWidth / 2) < maxTouchSize;
            const isVerticalCenter = Math.abs(touch.clientY - screenHeight / 2) < maxTouchSize;

            if (isHorizontalCenter && isVerticalCenter) {
                centerTouch = true;
            }

            touchTimeout = setTimeout(function() {
                if (!isSwiping) {
                    const side = touch.clientX < screenWidth / 2 ? "left" : "right";
                    sendMessage("longTouch", side);
                    longTouchSent = true;
                }
            }, touchCountsAsLongPress);
        }

        function handleTouchMove(event) {
            if (isSwiping || longTouchSent || isPinching) {
                return;
            }
            const touchMoveX = event.touches[0].clientX;
            const touchMoveY = event.touches[0].clientY;
            const deltaX = touchMoveX - touchStartX;
            const deltaY = touchMoveY - touchStartY;

            if (Math.abs(deltaX) > 10 || Math.abs(deltaY) > 10) {
                isSwiping = true;
                clearTimeout(touchTimeout);
            }
        }

        function handleTouchEnd(event) {
            if (isPinching) {
                return;
            }
            triggerTouchEvent(event);
            clearTimeout(touchTimeout);
            if (longTouchSent) {
                endLongTouch();
            } else if (isSwiping) {
                handleSwipe(event);
            } else if (centerTouch) {
                togglePlay();
                sendMessage("centerTouch", video.paused ? "play" : "pause");
            } else {
                handleOverlayTap();
            }

            event.preventDefault();
            event.stopPropagation();
        }

        function handleOverlayTap() {
            const now = Date.now();
            if (lastTapDate && now - lastTapDate < 300) {
                consecutiveSingleTaps += 1;
                handleDoubleTapSeek(event);
            } else {
                consecutiveSingleTaps = 0;
            }
            lastTapDate = now;
            if ((consecutiveSingleTaps ?? 0) < 1) {
                toggleOverlay();
            }
        }

        // Returns the position a relative seek should start from. While a seek is still in
        // flight video.currentTime hasn't caught up yet, so rapid taps would all measure from
        // the same stale time and fail to accumulate. In that case build on the last requested
        // target instead. window.pendingSeekTarget is cleared once the player reaches it (see
        // the 'seeked' listener) or after it goes stale.
        function seekBase() {
            if (window.pendingSeekTarget != null && (Date.now() - (window.pendingSeekTime || 0)) < 1500) {
                return window.pendingSeekTarget;
            }
            // Before playback starts, video.currentTime is still 0 even though the player is
            // queued to resume at startAtTime — measure relative to the intended start instead.
            const time = video.currentTime;
            if (!time && startAtTime) {
                return startAtTime;
            }
            return time;
        }

        function applySeekTarget(target) {
            window.pendingSeekTarget = target;
            window.pendingSeekTime = Date.now();
            video.currentTime = target;
            // Keep the resume target in sync so the loadedmetadata handler doesn't clobber a
            // seek made before playback started.
            startAtTime = target;
            // Push the new position to native immediately so the scrubber snaps to it,
            // instead of trailing until the next 1s currentTime tick.
            sendMessage("seek", target);
        }

        function smartSeekRelative(seekRel) {
            if (seekRel < 0) {
                showCaptionsTemporarily(Math.abs(seekRel));
            }
            const start = seekBase();
            const smartSeek = window.hasInactiveChapters || window.hasReorderedChapters;
            if (seekRel >= 0 || !smartSeek || !window.unwatchedChapters || window.unwatchedChapters.length === 0) {
                if (video.duration) {
                     applySeekTarget(Math.max(0, Math.min(start + seekRel, video.duration - 0.2)));
                } else {
                     applySeekTarget(Math.max(0, start + seekRel));
                }
                return;
            }

            let remaining = -seekRel;
            let cursor = start;
            const chapters = window.unwatchedChapters;
            const chapterEnd = (chapter) => chapter.endTime >= 0
                ? chapter.endTime
                : (video.duration || chapter.startTime);

            let idx = -1;
            for (let i = 0; i < chapters.length; i++) {
                if (chapters[i].startTime <= cursor
                    && (idx < 0 || chapters[i].startTime > chapters[idx].startTime)) {
                    idx = i;
                }
            }
            if (idx < 0) {
                applySeekTarget(Math.max(0, start + seekRel));
                return;
            }

            let startOfPlayback = chapters[idx].startTime;
            while (idx >= 0) {
                const chapter = chapters[idx];
                if (chapter.isActive) {
                    const available = Math.max(0, cursor - chapter.startTime);
                    if (remaining <= available) {
                        applySeekTarget(cursor - remaining);
                        return;
                    }
                    remaining -= available;
                    startOfPlayback = chapter.startTime;
                }
                idx--;
                if (idx < 0) {
                    break;
                }
                // the previous chapter in the order is entered at its end on the timeline
                cursor = chapterEnd(chapters[idx]);
            }
            applySeekTarget(Math.max(0, startOfPlayback));
        }

        function handleDoubleTapSeek(event) {
            event.stopPropagation();
            event.preventDefault();
            showOverlay();
            const touchEndX = event.changedTouches?.[0]?.clientX;
            const screenWidth = window.innerWidth;
            const seekRel = (touchEndX < screenWidth / 2 ? -1 : 1) * seekSeconds;
            smartSeekRelative(seekRel);
        }

        function triggerTouchEvent() {
            if (isSwiping || longTouchSent || centerTouch) {
                return;
            }
            const event = touchStartEvent;

            const newEvent = new event.constructor('touchstart', event);
            newEvent.isReTriggering = true;
            event.target.dispatchEvent(newEvent);

            setTimeout(function() {
                const endEvent = new event.constructor('touchend', event);
                endEvent.isReTriggering = true;
                event.target.dispatchEvent(endEvent);
            }, 0);
        }


        // Error handling
        if (!isNonEmbedding) {
            function checkError() {
                // the interstitial is the newer error screen; content warnings have a button to go on
                const errorContent = document.querySelector('.ytp-error-content')
                    || [...document.querySelectorAll('yt-interstitial-view-model')]
                        .find(e => !e.querySelector('button') && e.checkVisibility() && !(document.querySelector('video')?.currentTime > 0))
                if (errorContent) {
                    sendMessage("youtubeError", errorContent?.innerText);
                }
            }
            checkError()
            setTimeout(checkError, 1000);
            setTimeout(checkError, 3000);
            setTimeout(checkError, 5000);
            setTimeout(checkError, 10000);
        }


        // Handle link clicks
        document.addEventListener('click', function(event) {
            sendMessage("click");

            let target = event.target;
            let link = null;
            if (target.tagName === 'A') {
                link = target?.href;
            } else if (target.parentNode?.tagName === 'A') {
                link = target.parentNode?.href;
            } else if (target.parentNode?.parentNode?.tagName === 'A') {
                link = target.parentNode.parentNode?.href;
            } else if (target.className == "ytmThumbnailEndscreenElementScrim") {
                link = getLinkFromThumbnailEndscreenElementScrim(target);
            }

            if (link) {
                event.preventDefault();
                event.stopPropagation();
                sendMessage("urlClicked", link);
            }
        }, { capture: true });

        function getLinkFromThumbnailEndscreenElementScrim(target) {
            let container = target.closest('thumbnail-endscreen-element');
            if (!container) return;
            let img = container.querySelector('img[src*="i.ytimg.com/vi"]');
            if (!img) return;
            let match = img.src.match(new RegExp("vi(?:_webp)?/([^/]+)/"));
            if (match && match[1]) {
                return `https://www.youtube.com/watch?v=${match[1]}`;
            }
        }
    """
    }
}
// swiftlint:enable all
