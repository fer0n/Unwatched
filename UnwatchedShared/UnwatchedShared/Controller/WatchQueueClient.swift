//
//  WatchQueueClient.swift
//  UnwatchedShared
//

#if os(watchOS)
import Foundation
import Observation
import WatchConnectivity

public enum WatchQueueRequestError: Error, LocalizedError {
    case notSupported
    case phoneUnreachable
    case emptyReply

    public var errorDescription: String? {
        switch self {
        case .notSupported: String(localized: "watchQueueNotSupported")
        case .phoneUnreachable: String(localized: "watchQueuePhoneUnreachable")
        case .emptyReply: String(localized: "watchQueueEmptyReply")
        }
    }
}

@Observable
public final class WatchQueueClient: NSObject, WCSessionDelegate {
    public static let shared = WatchQueueClient()

    public private(set) var isRequesting = false
    public private(set) var lastError: String?
    public private(set) var lastUpdate: Date? = UserDefaults.standard.object(
        forKey: Const.watchQueueUpdatedDate
    ) as? Date

    /// What the phone is playing, as it last told us.
    public private(set) var remote: WatchRemoteState?

    /// Where the phone's volume landed, stamped so two turns onto the same value still register.
    public private(set) var remoteVolume: WatchVolumeReading?

    /// A speed the wearer has set but the phone has not confirmed yet, so stepping needs no
    /// round trip between taps.
    public private(set) var pendingSpeed: Double?

    public private(set) var totals: SyncTotals? = {
        guard let data = UserDefaults.standard.data(forKey: Const.watchSyncTotals) else { return nil }
        return try? SyncTotals.decoded(data)
    }()

    @ObservationIgnored private var speedTask: Task<Void, Never>?
    @ObservationIgnored private var didActivate = false

    @ObservationIgnored private var commandSequence = 0
    @ObservationIgnored private var pendingCommands = 0
    @ObservationIgnored private var editCount = 0
    @ObservationIgnored private var confirmed: WatchRemoteState?
    /// Held while a command is in flight.
    @ObservationIgnored private var deferred: WatchRemoteState?

    private static let speedDebounce = Duration.milliseconds(400)
    /// Further ahead means the phone's clock went back.
    private static let futureStampTolerance: TimeInterval = 60
    private static let activationAttempts = 50
    private static let staleAfter: TimeInterval = 10 * 60

    public var isReachable: Bool {
        WCSession.isSupported() && WCSession.default.isReachable
    }

    public func activate() {
        guard WCSession.isSupported(), !didActivate else { return }
        didActivate = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        if let error {
            Log.sync.error("watch queue: session activation failed: \(error.localizedDescription)")
        }
        // The latest context is waiting whether or not this app was running when it was sent.
        apply(context: session.receivedApplicationContext)
    }

    public func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        apply(context: context)
    }

    public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let value = WatchRemoteVolume.value(in: message) else { return }
        Task { @MainActor in
            remoteVolume = WatchVolumeReading(value: value, date: .now)
        }
    }

    private func apply(context: [String: Any]) {
        guard let state = WatchRemoteState.decoded(from: context) else { return }
        Task { @MainActor in
            receive(state)
        }
    }

    /// Ordered by the phone's build time, not arrival.
    @MainActor
    private func receive(_ state: WatchRemoteState) {
        guard isNewer(state) else { return }
        if pendingCommands > 0 {
            deferred = state
        } else {
            adopt(state)
        }
    }

    @MainActor
    private func isNewer(_ state: WatchRemoteState) -> Bool {
        guard let latest = (deferred ?? confirmed)?.positionDate, latest < Date.now.addingTimeInterval(Self.futureStampTolerance) else {
            return true
        }
        return state.positionDate > latest
    }

    @MainActor
    private func settle() {
        guard pendingCommands == 0, let state = deferred else { return }
        deferred = nil
        adopt(state)
    }

    /// Every state the phone sends lands here. The theme goes through to `UserDefaults` because
    /// the watch has to draw itself in it at launch, before the phone has been asked anything.
    @MainActor
    private func adopt(_ state: WatchRemoteState) {
        if let url = state.chapterImageUrl, let data = state.chapterImageData,
           ImageCacheManager.shared[url.absoluteString] == nil {
            ImageCacheManager.shared[url.absoluteString] = ImageCacheInfo(
                url: url, data: data, persistImage: false, persistColor: false
            )
        }
        confirmed = state
        remote = state
        if let theme = state.theme,
           theme != UserDefaults.standard.integer(forKey: Const.themeColor) {
            UserDefaults.standard.set(theme, forKey: Const.themeColor)
        }
        if let seekSeconds = state.defaultSeekSeconds,
           seekSeconds != UserDefaults.standard.double(forKey: Const.doubleTapSeekDuration) {
            UserDefaults.standard.set(seekSeconds, forKey: Const.doubleTapSeekDuration)
        }
    }

    // MARK: - Remote control

    public var remoteSpeed: Double {
        pendingSpeed ?? remote?.speed ?? 1
    }

    /// Shows the new speed at once and sends the last one of a flurry.
    @MainActor
    public func setRemoteSpeed(_ value: Double) {
        pendingSpeed = value
        applyOptimistically(.setSpeed(value))
        speedTask?.cancel()
        speedTask = Task { @MainActor in
            try? await Task.sleep(for: Self.speedDebounce)
            guard !Task.isCancelled else { return }
            await send(.setSpeed(value))
            if let pending = pendingSpeed, abs(pending - value) < 0.001 {
                pendingSpeed = nil
            }
        }
    }

    #if DEBUG
    @MainActor
    public func debugSetRemote(_ state: WatchRemoteState) {
        remote = state
    }
    #endif

    @MainActor
    public func refreshRemote() async {
        guard WCSession.isSupported() else { return }
        await waitForActivation()
        await sendRemote([WatchRemoteState.requestKey: true])
    }

    @MainActor
    @discardableResult
    public func send(_ command: WatchRemoteCommand) async -> Bool {
        guard WCSession.isSupported(), let message = try? command.message() else { return false }
        applyOptimistically(command)
        commandSequence += 1
        let sequence = commandSequence
        pendingCommands += 1
        await waitForActivation()
        let isDelivered = await sendRemote(message, sequence: sequence)
        pendingCommands -= 1
        settle()
        return isDelivered
    }

    /// Starts an item on the phone, drawn as playing here before the phone answers.
    @MainActor
    public func play(_ video: Video) async {
        guard WCSession.isSupported() else { return }
        remote = WatchRemoteState.starting(video, from: remote)
        await send(.play(video.youtubeId))
    }

    /// Queued rather than sent: the phone is usually out of range while the watch plays on its own.
    @MainActor
    public func report(_ command: WatchRemoteCommand) {
        guard WCSession.isSupported(), let message = try? command.message() else { return }
        Task { @MainActor in
            await waitForActivation()
            guard WCSession.default.activationState == .activated else { return }
            if case .setProgress(let youtubeId, _) = command {
                cancelQueuedProgress(of: youtubeId)
            }
            WCSession.default.transferUserInfo(message)
        }
    }

    /// Only the latest position matters, and each one waiting is delivered on its own.
    private func cancelQueuedProgress(of youtubeId: String) {
        for transfer in WCSession.default.outstandingUserInfoTransfers {
            guard case .setProgress(youtubeId, _)? = WatchRemoteCommand.decoded(from: transfer.userInfo) else {
                continue
            }
            transfer.cancel()
        }
    }

    /// Sent right away if the phone is in range, queued for later if it isn't.
    @MainActor
    public func deliver(_ command: WatchRemoteCommand) {
        guard WCSession.isSupported(), let message = try? command.message() else { return }
        editCount += 1
        Task { @MainActor in
            await waitForActivation()
            // never ahead of queued ones: a move refers to where the others ended up
            guard isReachable, !hasUndeliveredEdits, await sendRemote(message) else {
                report(command)
                return
            }
        }
    }

    /// Queue changes the phone hasn't heard of: a snapshot from it would undo them here.
    private var hasUndeliveredEdits: Bool {
        WCSession.default.outstandingUserInfoTransfers.contains {
            WatchRemoteCommand.decoded(from: $0.userInfo)?.editsQueue == true
        }
    }

    /// Every remote message is answered with the phone's state, so acting and drawing are one trip.
    @MainActor
    @discardableResult
    private func sendRemote(
        _ message: [String: Any],
        sequence: Int? = nil
    ) async -> Bool {
        await withCheckedContinuation { continuation in
            WCSession.default.sendMessage(message) { reply in
                let state = WatchRemoteState.decoded(from: reply)
                Task { @MainActor in
                    if let state {
                        self.receive(state)
                    } else if sequence == self.commandSequence {
                        self.revertOptimisticState()
                    }
                    continuation.resume(returning: true)
                }
            } errorHandler: { error in
                Task { @MainActor in
                    Log.sync.error("watch remote: \(error.localizedDescription)")
                    if sequence == self.commandSequence {
                        self.revertOptimisticState()
                    }
                    continuation.resume(returning: false)
                }
            }
        }
    }

    /// The command may not have reached the phone.
    @MainActor
    private func revertOptimisticState() {
        let state = deferred ?? confirmed
        deferred = nil
        if let state {
            adopt(state)
        } else {
            remote = nil
        }
    }

    @MainActor
    private func applyOptimistically(_ command: WatchRemoteCommand) {
        guard let next = remote?.applying(command) else { return }
        remote = next
    }

    // MARK: - Queue snapshot

    @MainActor
    public func requestSnapshot(userInitiated: Bool = true) async {
        guard !isRequesting else { return }
        guard WCSession.isSupported() else {
            lastError = WatchQueueRequestError.notSupported.localizedDescription
            return
        }
        isRequesting = true
        lastError = nil
        defer { isRequesting = false }

        await waitForActivation()

        do {
            var snapshot: WatchQueueSnapshot
            var editsBefore: Int
            repeat {
                editsBefore = editCount
                snapshot = try await request(WatchQueueSnapshot.requestKey)
            } while editsBefore != editCount
            try WatchQueueStore.replace(with: snapshot)
            lastUpdate = snapshot.createdDate
            UserDefaults.standard.set(snapshot.createdDate, forKey: Const.watchQueueUpdatedDate)
            Log.sync.info("watch queue: imported \(snapshot.items.count) items")
        } catch {
            Log.sync.error("watch queue: request failed: \(error)")
            if userInitiated {
                lastError = error.localizedDescription
            }
        }
    }

    /// The automatic refresh: only if asked for, only while reachable, only once stored rows are stale.
    @MainActor
    public func autoUpdateIfNeeded() async {
        guard UserDefaults.standard.object(forKey: Const.watchQueueFromPhone) as? Bool ?? true else { return }
        if let lastUpdate, Date.now.timeIntervalSince(lastUpdate) < Self.staleAfter {
            return
        }
        // Before reachability is read: the session is unreachable until `activate()` finishes.
        await waitForActivation()
        guard isReachable, !hasUndeliveredEdits else { return }
        await requestSnapshot(userInitiated: false)
    }

    /// Drops the snapshot store and the date gating the refresh, so the next launch asks again.
    @MainActor
    public func clearQueue() {
        do {
            try WatchQueueStore.clear()
        } catch {
            Log.sync.error("watch queue: could not clear the snapshot store: \(error)")
        }
        lastUpdate = nil
    }

    @MainActor
    public func requestTotals() async {
        guard WCSession.isSupported() else { return }
        await waitForActivation()
        do {
            let totals: SyncTotals = try await request(
                SyncTotals.requestKey
            )
            self.totals = totals
            UserDefaults.standard.set(try totals.encoded(), forKey: Const.watchSyncTotals)
            Log.sync.info("watch queue: iPhone holds \(totals.total) rows")
        } catch {
            Log.sync.error("watch queue: totals request failed: \(error)")
        }
    }

    @MainActor
    private func waitForActivation() async {
        activate()
        for _ in 0..<Self.activationAttempts {
            if WCSession.default.activationState == .activated { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func request<Payload: WatchPayload>(_ requestKey: String) async throws -> Payload {
        try await withCheckedThrowingContinuation { continuation in
            WCSession.default.sendMessage([requestKey: true]) { reply in
                guard let payload = Payload.decoded(from: reply) else {
                    continuation.resume(throwing: WatchQueueRequestError.emptyReply)
                    return
                }
                continuation.resume(returning: payload)
            } errorHandler: { error in
                continuation.resume(
                    throwing: (error as? WCError)?.code == .notReachable
                        ? WatchQueueRequestError.phoneUnreachable
                        : error
                )
            }
        }
    }
}
#endif
