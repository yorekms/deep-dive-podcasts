import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

@MainActor
final class AudioPlayerEngine: ObservableObject {
    static let shared = AudioPlayerEngine()
    static let supportedSpeeds: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    enum SleepTimerOption: String, CaseIterable, Identifiable {
        case off = "Off"
        case m15 = "15m"
        case m30 = "30m"
        case m45 = "45m"
        case endOfEpisode = "End of Episode"
        var id: String { rawValue }
    }

    @Published private(set) var activeEpisode: PodcastEpisode?
    @Published private(set) var upNextEpisode: PodcastEpisode?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 2400
    @Published private(set) var isUpNextPrebuffered: Bool = false
    @Published private(set) var resumedBannerTime: Double?
    @Published private(set) var errorBanner: String?

    @Published var playbackRate: Float {
        didSet {
            UserDefaults.standard.set(playbackRate, forKey: "resonance_speed_v1")
            queuePlayer.defaultRate = playbackRate
            if isPlaying && !isInInterEpisodePause {
                queuePlayer.rate = playbackRate
            }
            updateNowPlayingInfo()
        }
    }

    @Published var autoNextEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoNextEnabled, forKey: "resonance_autonext_v1")
            updateActionAtItemEnd()
            syncQueuedUpNextItem()
        }
    }

    @Published var sleepTimer: SleepTimerOption = .off {
        didSet { configureSleepTimer() }
    }
    @Published private(set) var sleepRemainingSeconds: Int?
    @Published private(set) var progressRevision: Int = 0

    // MARK: - Private Native CoreMedia State

    private let queuePlayer = AVQueuePlayer()
    private var playlistContext: [PodcastEpisode] = []
    private var currentPlayerItem: AVPlayerItem?
    private var currentItemLoadedAt: Date?
    private var currentItemIsLocal: Bool = false
    private var queuedSpacerItem: AVPlayerItem?
    private var spacerItemIDs: Set<ObjectIdentifier> = []
    private var isInInterEpisodePause: Bool = false
    private var queuedNextPlayerItem: AVPlayerItem?
    private var queuedNextDriveId: String?
    private var queuedNextInsertedAt: Date?
    private var queuedNextIsLocal: Bool = false
    private var itemToEpisode: [ObjectIdentifier: PodcastEpisode] = [:]

    private var timeObserverToken: Any?
    private var currentItemCancellable: AnyCancellable?
    private var itemStatusCancellable: AnyCancellable?
    private var timeControlCancellable: AnyCancellable?
    private var sleepCountdownTimer: Timer?
    private var prebufferTask: Task<Void, Never>?
    private var stallRecoveryTask: Task<Void, Never>?
    private var startupWatchdogTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var cachedArtworkImage: MPMediaItemArtwork?
    private var cachedArtworkURLString: String?

    // Background / Interruption / Retry State
    private var audioSessionConfigured: Bool = false
    private var explicitlyPausedByUser: Bool = false
    private var wasPlayingBeforeInterruption: Bool = false
    private var interruptionStartedAt: Date?
    private var lastSavedTimestamp: Double = 0
    private var countedCompletionForId: String?
    private var activeItemRetryCount: Int = 0
    private var consecutiveAutoSkipCount: Int = 0
    private var lastPrebufferRetryTime: Date = .distantPast
    private var transitionBgTaskId: UIBackgroundTaskIdentifier = .invalid

    private let defaults = UserDefaults.standard

    private init() {
        let savedSpeed = defaults.float(forKey: "resonance_speed_v1")
        self.playbackRate = Self.supportedSpeeds.contains(savedSpeed) ? savedSpeed : 1.0
        if defaults.object(forKey: "resonance_autonext_v1") == nil {
            self.autoNextEnabled = true
        } else {
            self.autoNextEnabled = defaults.bool(forKey: "resonance_autonext_v1")
        }

        queuePlayer.automaticallyWaitsToMinimizeStalling = true
        queuePlayer.defaultRate = playbackRate
        updateActionAtItemEnd()

        configureAudioSession(forceCategory: true)
        configureRemoteCommands()
        observeQueueCurrentItemAndTimeControl()
        registerSystemNotifications()
        attachPeriodicTimeObserver()
    }

    // MARK: - Audio Session (Background Audio + CarPlay Spoken-Audio Pause/Resume)

    private func configureAudioSession(forceCategory: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        if forceCategory || !audioSessionConfigured {
            do {
                // `.spokenAudio` + `.longFormAudio` gives true Apple Podcasts / Overcast OS behavior:
                // - CarPlay Maps navigation prompts pause the podcast briefly instead of ducking over speech.
                // - Siri CarPlay incoming text-message dictation sends clean Interruption notifications while locked.
                try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio, options: [])
                audioSessionConfigured = true
            } catch {
                // Fallback without route-sharing policy if sideloaded under a free personal Apple ID provisioning profile
                if (try? session.setCategory(.playback, mode: .spokenAudio, options: [])) != nil {
                    audioSessionConfigured = true
                }
            }
        }
        do {
            try session.setActive(true)
        } catch {
            // Only re-apply category if activation itself failed
            try? session.setCategory(.playback, mode: .spokenAudio, options: [])
            try? session.setActive(true)
        }
    }

    private func updateActionAtItemEnd() {
        queuePlayer.actionAtItemEnd = (autoNextEnabled && sleepTimer != .endOfEpisode) ? .advance : .pause
    }

    // MARK: - Queue & Playback Control

    func setPlaylistContext(_ episodes: [PodcastEpisode]) {
        self.playlistContext = episodes
        recomputeUpNext()
    }

    func refreshUpNextIfNeeded() {
        if upNextEpisode == nil && activeEpisode != nil {
            recomputeUpNext()
        }
    }

    var lastActiveDriveId: String? {
        defaults.string(forKey: "resonance_last_drive_id_v1")
    }

    func loadEpisode(_ episode: PodcastEpisode, playlist: [PodcastEpisode]? = nil, autoPlay: Bool = true, isAutoSkip: Bool = false) {
        if let playlist, !playlist.isEmpty {
            self.playlistContext = playlist
        }
        saveCurrentPositionIfNeeded()
        stallRecoveryTask?.cancel()
        startupWatchdogTask?.cancel()
        prebufferTask?.cancel()

        if !isAutoSkip {
            errorBanner = nil
            consecutiveAutoSkipCount = 0
        }
        resumedBannerTime = nil
        countedCompletionForId = nil
        lastSavedTimestamp = 0
        activeItemRetryCount = 0

        activeEpisode = episode
        defaults.set(episode.driveId, forKey: "resonance_last_drive_id_v1")
        duration = max(60, episode.durationSeconds)

        let savedSec = savedPosition(for: episode.driveId)
        let shouldRestore = savedSec > 5 && savedSec < (duration - 15)
        currentTime = shouldRestore ? savedSec : 0
        if shouldRestore {
            resumedBannerTime = savedSec
        }

        // On cold launch (`autoPlay == false`), populate the Player UI cleanly WITHOUT opening remote HTTP
        // streams or starting a 40 MB Up-Next pre-buffer download that starves the first podcast the user plays!
        if !autoPlay {
            explicitlyPausedByUser = true
            isPlaying = false
            isBuffering = false
            itemStatusCancellable?.cancel()
            queuePlayer.pause()
            queuePlayer.removeAllItems()
            itemToEpisode.removeAll()
            currentPlayerItem = nil
            currentItemLoadedAt = nil
            currentItemIsLocal = false
            queuedSpacerItem = nil
            spacerItemIDs.removeAll()
            isInInterEpisodePause = false
            queuedNextPlayerItem = nil
            queuedNextDriveId = nil
            queuedNextInsertedAt = nil
            queuedNextIsLocal = false
            upNextEpisode = computeAdjacentEpisode(offset: 1)
            isUpNextPrebuffered = upNextEpisode.map { OfflineStore.shared.playableLocalFileURL(for: $0.driveId) != nil } ?? false
            loadLockScreenArtwork(for: episode)
            endTransitionBackgroundTask()
            updateNowPlayingInfo()
            return
        }

        guard let (item, isLocal) = buildPlayerItem(for: episode) else {
            errorBanner = "Unable to resolve audio URL for this episode."
            return
        }

        explicitlyPausedByUser = false
        beginTransitionBackgroundTask()
        queuePlayer.removeAllItems()
        itemToEpisode.removeAll()
        currentPlayerItem = item
        currentItemLoadedAt = Date()
        currentItemIsLocal = isLocal
        queuedSpacerItem = nil
        spacerItemIDs.removeAll()
        isInInterEpisodePause = false
        queuedNextPlayerItem = nil
        queuedNextDriveId = nil
        queuedNextInsertedAt = nil
        queuedNextIsLocal = false
        itemToEpisode[ObjectIdentifier(item)] = episode

        updateActionAtItemEnd()
        queuePlayer.insert(item, after: nil)

        observeActiveItem(item, initialSeekSeconds: shouldRestore ? savedSec : nil)
        recomputeUpNext()
        loadLockScreenArtwork(for: episode)
        activateAndPlay()
        armStartupWatchdog(for: episode.driveId)
    }

    func togglePlayPause() {
        if isPlaying {
            pause(byUser: true)
        } else {
            play()
        }
    }

    func play() {
        guard let ep = activeEpisode else { return }
        explicitlyPausedByUser = false
        wasPlayingBeforeInterruption = false
        consecutiveAutoSkipCount = 0

        if isInInterEpisodePause {
            playNextEpisode()
            return
        }

        // If cold-launched lazily (currentPlayerItem == nil), failed, or paused >20 min on a remote GitHub 30-min JWT,
        // load a fresh AVPlayerItem cleanly so playback starts on the first tap without ever hanging on "Buffering...".
        let staleRemote = !currentItemIsLocal && (currentItemLoadedAt.map { Date().timeIntervalSince($0) > 1200 } ?? true)
        if currentPlayerItem == nil
            || queuePlayer.currentItem == nil
            || currentPlayerItem?.status == .failed
            || staleRemote {
            loadEpisode(ep, autoPlay: true)
            return
        }

        activateAndPlay()
        armStartupWatchdog(for: ep.driveId)
    }

    func pause(byUser: Bool = true) {
        if byUser {
            explicitlyPausedByUser = true
            wasPlayingBeforeInterruption = false
        }
        stallRecoveryTask?.cancel()
        startupWatchdogTask?.cancel()
        queuePlayer.pause()
        isPlaying = false
        isBuffering = false
        saveCurrentPositionIfNeeded(force: true)
        updateNowPlayingInfo()
    }

    func skip(by deltaSeconds: Double) {
        guard activeEpisode != nil else { return }
        let target = max(0, min(duration, currentTime + deltaSeconds))
        seek(to: target)
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(duration, seconds))
        currentTime = clamped
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        queuePlayer.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.saveCurrentPositionIfNeeded(force: true)
                self?.updateNowPlayingInfo()
            }
        }
    }

    func restartFromBeginning() {
        resumedBannerTime = nil
        if let id = activeEpisode?.driveId {
            savePosition(0, for: id)
        }
        seek(to: 0)
    }

    func playNextEpisode() {
        guard let current = activeEpisode else { return }
        if currentTime > 5 && (currentTime >= duration * 0.88 || (duration - currentTime) <= 120) {
            markEpisodeCompleted(current.driveId)
        }
        guard let next = upNextEpisode ?? computeAdjacentEpisode(offset: 1) else { return }
        // Manual Next skips the 2-second inter-episode spacer so user-triggered skips are instant!
        if let spacer = queuedSpacerItem, queuePlayer.currentItem !== spacer {
            queuePlayer.remove(spacer)
            spacerItemIDs.remove(ObjectIdentifier(spacer))
            queuedSpacerItem = nil
        }
        // If AVQueuePlayer already has a healthy queued item for `next`, advance natively with 0ms gap!
        if let queued = queuedNextPlayerItem,
           queuedNextDriveId == next.driveId,
           queued.status != .failed,
           queuePlayer.items().contains(where: { $0 === queued }) {
            explicitlyPausedByUser = false
            isInInterEpisodePause = false
            queuePlayer.defaultRate = playbackRate
            queuePlayer.advanceToNextItem()
            if queuePlayer.currentItem === queued {
                handleNativeQueueAdvance(to: queued)
            }
            return
        }
        loadEpisode(next, autoPlay: true)
    }

    func playPreviousEpisode() {
        if currentTime > 5 {
            seek(to: 0)
            return
        }
        if let prev = computeAdjacentEpisode(offset: -1) {
            loadEpisode(prev, autoPlay: true)
        }
    }

    // MARK: - Progress & Listen Count Persistence

    func savedPosition(for driveId: String) -> Double {
        defaults.double(forKey: "res_pos_\(driveId)")
    }

    func savePosition(_ seconds: Double, for driveId: String) {
        if seconds <= 2 {
            defaults.removeObject(forKey: "res_pos_\(driveId)")
        } else {
            defaults.set(seconds, forKey: "res_pos_\(driveId)")
        }
    }

    func playCount(for driveId: String) -> Int {
        defaults.integer(forKey: "res_cnt_\(driveId)")
    }

    func isListened(_ driveId: String) -> Bool {
        playCount(for: driveId) > 0
    }

    func setPlayCount(_ count: Int, for driveId: String) {
        let clamped = max(0, count)
        if clamped == 0 {
            defaults.removeObject(forKey: "res_cnt_\(driveId)")
        } else {
            defaults.set(clamped, forKey: "res_cnt_\(driveId)")
        }
        progressRevision &+= 1
    }

    @discardableResult
    func incrementPlayCount(for driveId: String) -> Int {
        let next = playCount(for: driveId) + 1
        setPlayCount(next, for: driveId)
        return next
    }

    func markEpisodeCompleted(_ driveId: String) {
        guard countedCompletionForId != driveId else { return }
        countedCompletionForId = driveId
        incrementPlayCount(for: driveId)
        savePosition(0, for: driveId)
    }

    // MARK: - Internal AVQueuePlayer Gapless Queuing & Pre-Buffering

    private func activateAndPlay() {
        configureAudioSession(forceCategory: false)
        queuePlayer.defaultRate = playbackRate
        if queuePlayer.currentItem?.status == .readyToPlay {
            queuePlayer.playImmediately(atRate: playbackRate)
        } else {
            queuePlayer.play()
        }
        isPlaying = true
        updateNowPlayingInfo()
    }

    private func inferredMIMEType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "m4a", "mp4", "m4b": return "audio/mp4"
        default: return "audio/mp4"
        }
    }

    private func buildPlayerItem(for episode: PodcastEpisode, preferFreshRemote: Bool = false) -> (AVPlayerItem, Bool)? {
        if !preferFreshRemote, let localURL = OfflineStore.shared.playableLocalFileURL(for: episode.driveId) {
            let asset = AVURLAsset(url: localURL)
            let item = AVPlayerItem(asset: asset)
            item.audioTimePitchAlgorithm = .timeDomain
            return (item, true)
        }
        guard let remoteURL = episode.primaryRemoteStreamURL else { return nil }
        // CRITICAL: GitHub Releases 302-redirects .m4a files to an extensionless Azure/GitHub UUID URL
        // with `Content-Type: application/octet-stream`. iOS 17+ CoreMedia rejects that with -11828/-12847
        // unless we explicitly declare the container MIME type via AVURLAssetOverrideMIMETypeKey ("audio/mp4").
        let asset = AVURLAsset(
            url: remoteURL,
            options: [AVURLAssetOverrideMIMETypeKey: inferredMIMEType(for: remoteURL)]
        )
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        // Keep initial forward buffer snappy (10s) so cold-launch playback starts right away without stalling on "Buffering..."
        item.preferredForwardBufferDuration = 10
        return (item, false)
    }

    private func armStartupWatchdog(for expectedDriveId: String) {
        startupWatchdogTask?.cancel()
        startupWatchdogTask = Task { [weak self] in
            // 1. After 3.0s, nudge CoreMedia if item is readyToPlay but hesitant in .toMinimizeStalls
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      !self.explicitlyPausedByUser,
                      self.activeEpisode?.driveId == expectedDriveId,
                      self.queuePlayer.timeControlStatus != .playing else { return }
                self.configureAudioSession(forceCategory: false)
                self.queuePlayer.defaultRate = self.playbackRate
                if self.currentPlayerItem?.status == .readyToPlay {
                    self.queuePlayer.playImmediately(atRate: self.playbackRate)
                } else {
                    self.queuePlayer.play()
                }
            }

            // 2. After 20.0s total (giving 100+ MB archive ftypdash episodes room on cellular),
            //    only rebuild if CoreMedia still hasn't opened headers or buffered any bytes at all.
            try? await Task.sleep(nanoseconds: 17_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      !self.explicitlyPausedByUser,
                      self.activeEpisode?.driveId == expectedDriveId,
                      self.queuePlayer.timeControlStatus != .playing,
                      let ep = self.activeEpisode,
                      let cur = self.currentPlayerItem,
                      (cur.status != .readyToPlay || cur.loadedTimeRanges.isEmpty),
                      self.activeItemRetryCount < 2 else { return }
                self.activeItemRetryCount += 1
                if let (freshItem, isLocal) = self.buildPlayerItem(for: ep, preferFreshRemote: true) {
                    self.replaceActiveItemPreservingQueue(with: freshItem, isLocal: isLocal, for: ep, resumeAt: self.currentTime)
                }
            }
        }
    }

    private func observeQueueCurrentItemAndTimeControl() {
        // Observe CoreMedia's native AVQueuePlayer item transitions directly so locked-screen Auto-Next
        // NEVER calls removeAllItems() and NEVER interrupts the background audio pipeline!
        currentItemCancellable = queuePlayer.publisher(for: \.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newItem in
                guard let self, let newItem else { return }
                if self.currentPlayerItem !== newItem {
                    self.handleNativeQueueAdvance(to: newItem)
                }
            }

        timeControlCancellable = queuePlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tcStatus in
                guard let self else { return }
                switch tcStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                    self.errorBanner = nil
                    self.activeItemRetryCount = 0
                    self.consecutiveAutoSkipCount = 0
                    self.stallRecoveryTask?.cancel()
                    self.startupWatchdogTask?.cancel()
                    self.endTransitionBackgroundTask()
                    // Now that audio is actively flowing, safely queue & pre-buffer Up Next without competing with startup!
                    self.ensureUpNextQueuedAndPrebufferedAfterPlaybackStarts()
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                @unknown default:
                    break
                }
                self.updateNowPlayingInfo()
            }
    }

    private func handleNativeQueueAdvance(to newItem: AVPlayerItem) {
        // 2.0-second lock-screen-safe silent breathing pause between episodes (keeps CoreAudio active on CarPlay/lock screen!)
        if spacerItemIDs.contains(ObjectIdentifier(newItem)) {
            if let finishedEp = activeEpisode {
                markEpisodeCompleted(finishedEp.driveId)
            }
            itemStatusCancellable?.cancel()
            startupWatchdogTask?.cancel()
            isInInterEpisodePause = true
            currentPlayerItem = newItem
            currentItemIsLocal = true
            currentItemLoadedAt = Date()
            if queuedSpacerItem === newItem {
                queuedSpacerItem = nil
            }
            // Play the 2.0s silent WAV at 1.0× so the gap is always an exact 2.0 real seconds regardless of podcast speed
            queuePlayer.defaultRate = playbackRate
            if !explicitlyPausedByUser {
                queuePlayer.playImmediately(atRate: 1.0)
            }
            return
        }

        guard let nextEp = itemToEpisode[ObjectIdentifier(newItem)] else { return }
        isInInterEpisodePause = false
        if let finishedEp = activeEpisode, finishedEp.driveId != nextEp.driveId {
            markEpisodeCompleted(finishedEp.driveId)
        }

        let oldId = currentPlayerItem.map(ObjectIdentifier.init)
        if let oldId {
            itemToEpisode.removeValue(forKey: oldId)
            spacerItemIDs.remove(oldId)
        }

        let promotedWasLocal = (queuedNextPlayerItem === newItem) ? queuedNextIsLocal : (OfflineStore.shared.playableLocalFileURL(for: nextEp.driveId) != nil)
        currentPlayerItem = newItem
        currentItemLoadedAt = Date()
        currentItemIsLocal = promotedWasLocal
        if queuedNextPlayerItem === newItem {
            queuedNextPlayerItem = nil
            queuedNextDriveId = nil
            queuedNextInsertedAt = nil
            queuedNextIsLocal = false
        }

        activeEpisode = nextEp
        defaults.set(nextEp.driveId, forKey: "resonance_last_drive_id_v1")
        currentTime = 0
        duration = max(60, nextEp.durationSeconds)
        countedCompletionForId = nil
        resumedBannerTime = nil
        errorBanner = nil
        activeItemRetryCount = 0
        lastSavedTimestamp = 0

        if sleepTimer == .endOfEpisode {
            sleepTimer = .off
            pause(byUser: true)
            observeActiveItem(newItem, initialSeekSeconds: nil)
            recomputeUpNext()
            loadLockScreenArtwork(for: nextEp)
            updateNowPlayingInfo()
            return
        }

        observeActiveItem(newItem, initialSeekSeconds: nil)
        if !explicitlyPausedByUser {
            queuePlayer.defaultRate = playbackRate
            if newItem.status == .readyToPlay {
                queuePlayer.playImmediately(atRate: playbackRate)
            } else {
                queuePlayer.play()
            }
            isPlaying = true
            armStartupWatchdog(for: nextEp.driveId)
        }
        recomputeUpNext()
        loadLockScreenArtwork(for: nextEp)
        updateNowPlayingInfo()
    }

    private func observeActiveItem(_ item: AVPlayerItem, initialSeekSeconds: Double?) {
        itemStatusCancellable?.cancel()
        isBuffering = (!explicitlyPausedByUser && item.status != .readyToPlay)

        itemStatusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.currentPlayerItem === item else { return }
                switch status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.errorBanner = nil
                    let itemSeconds = item.duration.seconds
                    if itemSeconds.isFinite && itemSeconds > 30 {
                        self.duration = itemSeconds
                    }
                    let startPlayback: () -> Void = { [weak self] in
                        guard let self, self.currentPlayerItem === item, !self.explicitlyPausedByUser else { return }
                        self.queuePlayer.defaultRate = self.playbackRate
                        self.queuePlayer.playImmediately(atRate: self.playbackRate)
                        self.isPlaying = true
                        self.updateNowPlayingInfo()
                    }
                    if let seekSec = initialSeekSeconds, seekSec > 3 {
                        let cm = CMTime(seconds: seekSec, preferredTimescale: 600)
                        self.queuePlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                            Task { @MainActor in
                                startPlayback()
                            }
                        }
                    } else {
                        startPlayback()
                    }
                    self.endTransitionBackgroundTask()
                    self.updateNowPlayingInfo()
                case .failed:
                    self.isBuffering = false
                    self.handleActiveItemFailure()
                case .unknown:
                    self.isBuffering = !self.explicitlyPausedByUser
                @unknown default:
                    break
                }
            }
    }

    private func handleActiveItemFailure() {
        guard let ep = activeEpisode else { return }
        activeItemRetryCount += 1
        let resumeAt = currentTime

        // Retries 1 & 2: Mint a fresh GitHub Release 302 signed URL (handles 30-min JWT expiry or transient cell drops!)
        if activeItemRetryCount <= 2, let (freshItem, isLocal) = buildPlayerItem(for: ep, preferFreshRemote: true) {
            beginTransitionBackgroundTask()
            let delayNs: UInt64 = activeItemRetryCount == 1 ? 1_000_000_000 : 3_000_000_000
            let expectedDriveId = ep.driveId
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayNs)
                await MainActor.run {
                    guard let self, self.activeEpisode?.driveId == expectedDriveId else { return }
                    self.replaceActiveItemPreservingQueue(with: freshItem, isLocal: isLocal, for: ep, resumeAt: resumeAt)
                }
            }
            return
        }

        // Retry 3: If Auto-Next is enabled and this episode cannot stream right now, advance automatically (up to 2 skips)
        // so driving stays hands-free without infinite looping when genuinely offline!
        if autoNextEnabled && !explicitlyPausedByUser && consecutiveAutoSkipCount < 2,
           let nextEp = upNextEpisode ?? computeAdjacentEpisode(offset: 1) {
            consecutiveAutoSkipCount += 1
            errorBanner = "Skipped unavailable stream — playing next episode."
            loadEpisode(nextEp, autoPlay: true, isAutoSkip: true)
            return
        }

        let errNote = currentPlayerItem?.error?.localizedDescription
        if let errNote, !errNote.isEmpty {
            errorBanner = "Stream interrupted (\(errNote)) — check signal or tap Save Offline."
        } else {
            errorBanner = "Stream interrupted — check signal or tap Offline to save onto iPhone."
        }
        isPlaying = false
        endTransitionBackgroundTask()
        updateNowPlayingInfo()
    }

    private func replaceActiveItemPreservingQueue(with freshItem: AVPlayerItem, isLocal: Bool, for ep: PodcastEpisode, resumeAt: Double) {
        queuePlayer.removeAllItems()
        itemToEpisode.removeAll()
        currentPlayerItem = freshItem
        currentItemLoadedAt = Date()
        currentItemIsLocal = isLocal
        queuedSpacerItem = nil
        spacerItemIDs.removeAll()
        isInInterEpisodePause = false
        queuedNextPlayerItem = nil
        queuedNextDriveId = nil
        queuedNextInsertedAt = nil
        queuedNextIsLocal = false
        itemToEpisode[ObjectIdentifier(freshItem)] = ep

        updateActionAtItemEnd()
        queuePlayer.insert(freshItem, after: nil)
        observeActiveItem(freshItem, initialSeekSeconds: resumeAt > 3 ? resumeAt : nil)
        if !explicitlyPausedByUser {
            activateAndPlay()
            armStartupWatchdog(for: ep.driveId)
        }
        syncQueuedUpNextItem()
    }

    private func recomputeUpNext() {
        let next = computeAdjacentEpisode(offset: 1)
        upNextEpisode = next
        syncQueuedUpNextItem()
    }

    private func computeAdjacentEpisode(offset: Int) -> PodcastEpisode? {
        let primaryList = playlistContext.isEmpty ? CatalogService.shared.episodes : playlistContext
        if let cur = activeEpisode, primaryList.count > 1,
           let idx = primaryList.firstIndex(where: { $0.driveId == cur.driveId }) {
            let nextIdx = (idx + offset + primaryList.count) % primaryList.count
            let candidate = primaryList[nextIdx]
            if candidate.driveId != cur.driveId {
                return candidate
            }
        }

        // Fallback if playlistContext had only 1 episode (e.g. single download or narrow search filter):
        // always continue seamlessly into the rest of the catalog so Auto-Next never dies!
        let catalogAll = CatalogService.shared.episodes
        guard !catalogAll.isEmpty else { return nil }
        guard let cur = activeEpisode else { return catalogAll.first }

        let sameHubUnplayed = catalogAll.first {
            $0.driveId != cur.driveId && $0.primaryHub == cur.primaryHub && !isListened($0.driveId)
        }
        if let sameHubUnplayed { return sameHubUnplayed }

        let anyUnplayed = catalogAll.first {
            $0.driveId != cur.driveId && !isListened($0.driveId)
        }
        if let anyUnplayed { return anyUnplayed }

        if let idx = catalogAll.firstIndex(where: { $0.driveId == cur.driveId }), catalogAll.count > 1 {
            let nextIdx = (idx + offset + catalogAll.count) % catalogAll.count
            return catalogAll[nextIdx]
        }
        return catalogAll.first { $0.driveId != cur.driveId }
    }

    private func insertUpNextWithSpacer(nextItem: AVPlayerItem, isLocal: Bool, nextEp: PodcastEpisode, after curItem: AVPlayerItem) {
        var anchor = curItem
        if let silenceURL = OfflineStore.shared.interEpisodeSilenceURL(durationSeconds: 2.0) {
            let spacer = AVPlayerItem(url: silenceURL)
            if queuePlayer.canInsert(spacer, after: curItem) {
                queuePlayer.insert(spacer, after: curItem)
                queuedSpacerItem = spacer
                spacerItemIDs.insert(ObjectIdentifier(spacer))
                anchor = spacer
            }
        }
        if queuePlayer.canInsert(nextItem, after: anchor) {
            queuePlayer.insert(nextItem, after: anchor)
            queuedNextPlayerItem = nextItem
            queuedNextDriveId = nextEp.driveId
            queuedNextInsertedAt = Date()
            queuedNextIsLocal = isLocal
            itemToEpisode[ObjectIdentifier(nextItem)] = nextEp
        }
    }

    private func syncQueuedUpNextItem(forceFreshRemote: Bool = false) {
        prebufferTask?.cancel()
        if let queued = queuedNextPlayerItem {
            if queuePlayer.currentItem !== queued {
                queuePlayer.remove(queued)
                itemToEpisode.removeValue(forKey: ObjectIdentifier(queued))
            }
            queuedNextPlayerItem = nil
            queuedNextDriveId = nil
            queuedNextInsertedAt = nil
            queuedNextIsLocal = false
        }
        if let spacer = queuedSpacerItem {
            if queuePlayer.currentItem !== spacer {
                queuePlayer.remove(spacer)
                spacerItemIDs.remove(ObjectIdentifier(spacer))
            }
            queuedSpacerItem = nil
        }

        updateActionAtItemEnd()

        guard autoNextEnabled, sleepTimer != .endOfEpisode, let nextEp = upNextEpisode else {
            isUpNextPrebuffered = false
            return
        }

        let hasLocalNext = OfflineStore.shared.playableLocalFileURL(for: nextEp.driveId) != nil
        isUpNextPrebuffered = hasLocalNext

        // Do not open remote Up-Next streams or download 40 MB prebuffers until active playback is actually flowing,
        // so the current episode gets 100% of startup bandwidth and starts instantaneously!
        guard let curItem = currentPlayerItem, !isInInterEpisodePause else { return }
        let currentlyFlowing = (queuePlayer.timeControlStatus == .playing)

        if hasLocalNext || currentlyFlowing {
            if let (nextItem, isLocal) = buildPlayerItem(for: nextEp, preferFreshRemote: forceFreshRemote) {
                insertUpNextWithSpacer(nextItem: nextItem, isLocal: isLocal, nextEp: nextEp, after: curItem)
                isUpNextPrebuffered = isLocal
            }
        }

        // Pre-download next episode onto local flash storage ONLY once active playback is flowing!
        if !isUpNextPrebuffered && currentlyFlowing {
            startPrebufferTask(for: nextEp, initialDelayNs: 3_000_000_000)
        }
    }

    private func ensureUpNextQueuedAndPrebufferedAfterPlaybackStarts() {
        guard !isInInterEpisodePause, autoNextEnabled, sleepTimer != .endOfEpisode, let nextEp = upNextEpisode, let curItem = currentPlayerItem else {
            return
        }
        if queuedNextPlayerItem == nil || queuedNextDriveId != nextEp.driveId {
            if let spacer = queuedSpacerItem, queuePlayer.currentItem !== spacer {
                queuePlayer.remove(spacer)
                spacerItemIDs.remove(ObjectIdentifier(spacer))
                queuedSpacerItem = nil
            }
            if let (nextItem, isLocal) = buildPlayerItem(for: nextEp) {
                insertUpNextWithSpacer(nextItem: nextItem, isLocal: isLocal, nextEp: nextEp, after: curItem)
                isUpNextPrebuffered = isLocal
            }
        }
        if !isUpNextPrebuffered && prebufferTask == nil {
            startPrebufferTask(for: nextEp, initialDelayNs: 3_000_000_000)
        }
    }

    private func startPrebufferTask(for nextEp: PodcastEpisode, initialDelayNs: UInt64 = 1_500_000_000) {
        prebufferTask?.cancel()
        lastPrebufferRetryTime = Date()
        let activeId = activeEpisode?.driveId
        prebufferTask = Task { [weak self] in
            defer {
                Task { @MainActor in
                    self?.prebufferTask = nil
                }
            }
            if initialDelayNs > 0 {
                try? await Task.sleep(nanoseconds: initialDelayNs)
            }
            guard !Task.isCancelled else { return }
            if let localFile = await OfflineStore.shared.prebufferForUpNext(nextEp, protectedDriveId: activeId) {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self,
                          self.upNextEpisode?.driveId == nextEp.driveId,
                          self.activeEpisode?.driveId != nextEp.driveId else { return }
                    self.isUpNextPrebuffered = true
                    // Upgrade queued AVPlayerItem to local file:// URL so it never touches cellular or expired 30-min GitHub JWTs!
                    if let oldQueued = self.queuedNextPlayerItem, self.queuePlayer.currentItem !== oldQueued {
                        self.queuePlayer.remove(oldQueued)
                        self.itemToEpisode.removeValue(forKey: ObjectIdentifier(oldQueued))
                    }
                    let localItem = AVPlayerItem(url: localFile)
                    localItem.audioTimePitchAlgorithm = .timeDomain
                    if let cur = self.currentPlayerItem, self.queuePlayer.currentItem === cur {
                        let anchor: AVPlayerItem
                        if let spacer = self.queuedSpacerItem, self.queuePlayer.items().contains(where: { $0 === spacer }) {
                            anchor = spacer
                        } else if !self.isInInterEpisodePause, let silenceURL = OfflineStore.shared.interEpisodeSilenceURL(durationSeconds: 2.0) {
                            let newSpacer = AVPlayerItem(url: silenceURL)
                            if self.queuePlayer.canInsert(newSpacer, after: cur) {
                                self.queuePlayer.insert(newSpacer, after: cur)
                                self.queuedSpacerItem = newSpacer
                                self.spacerItemIDs.insert(ObjectIdentifier(newSpacer))
                                anchor = newSpacer
                            } else {
                                anchor = cur
                            }
                        } else {
                            anchor = cur
                        }
                        if self.queuePlayer.canInsert(localItem, after: anchor) {
                            self.queuePlayer.insert(localItem, after: anchor)
                            self.queuedNextPlayerItem = localItem
                            self.queuedNextDriveId = nextEp.driveId
                            self.queuedNextInsertedAt = Date()
                            self.queuedNextIsLocal = true
                            self.itemToEpisode[ObjectIdentifier(localItem)] = nextEp
                        }
                    }
                }
            }
        }
    }

    // MARK: - Periodic Observer & Pre-End JWT Freshness Guard

    private func attachPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = queuePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                guard let self, !self.isInInterEpisodePause, let ep = self.activeEpisode else { return }
                let sec = cmTime.seconds
                guard sec.isFinite && sec >= 0 else { return }
                self.currentTime = sec
                if abs(sec - self.lastSavedTimestamp) >= 4.0 {
                    self.lastSavedTimestamp = sec
                    self.savePosition(sec, for: ep.driveId)
                }
                if self.duration > 60 && sec > 10 && (sec >= self.duration * 0.90 || (self.duration - sec) <= 90) {
                    self.markEpisodeCompleted(ep.driveId)
                }

                // Background Auto-Next Health Watchdog:
                // GitHub Releases 302 JWT tokens expire after 30 minutes (1800s).
                // If an episode is >15 min in and Up Next wasn't downloaded to local disk yet,
                // refresh the remote AVPlayerItem ~120s before the end so its token is 100% fresh!
                guard self.autoNextEnabled, self.sleepTimer != .endOfEpisode else { return }
                if self.upNextEpisode == nil {
                    self.recomputeUpNext()
                    return
                }
                guard let nextEp = self.upNextEpisode else { return }
                let remaining = self.duration - sec

                // If prebuffer failed earlier (e.g. dead zone), retry while cellular is back & audio is actively playing
                if self.queuePlayer.timeControlStatus == .playing
                    && sec > 4
                    && !self.queuedNextIsLocal
                    && self.prebufferTask == nil
                    && Date().timeIntervalSince(self.lastPrebufferRetryTime) > 90 {
                    self.startPrebufferTask(for: nextEp)
                }

                // Within 2 minutes of episode end: ensure queued item is either local file:// OR has a fresh (<15m) JWT!
                if remaining <= 120 && remaining > 4 && !self.queuedNextIsLocal {
                    let age = self.queuedNextInsertedAt.map { Date().timeIntervalSince($0) } ?? 9999
                    let needsRefresh = self.queuedNextPlayerItem == nil
                        || self.queuedNextPlayerItem?.status == .failed
                        || age > 900
                    if needsRefresh {
                        self.syncQueuedUpNextItem(forceFreshRemote: false)
                    }
                }
            }
        }
    }

    private func saveCurrentPositionIfNeeded(force: Bool = false) {
        guard let ep = activeEpisode, currentTime > 3 else { return }
        if force || abs(currentTime - lastSavedTimestamp) >= 2.0 {
            lastSavedTimestamp = currentTime
            savePosition(currentTime, for: ep.driveId)
        }
    }

    // MARK: - Background Task Helpers

    private func beginTransitionBackgroundTask() {
        endTransitionBackgroundTask()
        transitionBgTaskId = UIApplication.shared.beginBackgroundTask(withName: "ResonanceAudioTransition") { [weak self] in
            Task { @MainActor in
                self?.endTransitionBackgroundTask()
            }
        }
    }

    private func endTransitionBackgroundTask() {
        guard transitionBgTaskId != .invalid else { return }
        UIApplication.shared.endBackgroundTask(transitionBgTaskId)
        transitionBgTaskId = .invalid
    }

    // MARK: - System Notifications: Gapless Item End, Stall Recovery, Siri Resume & Earbud Removal

    private func registerSystemNotifications() {
        let nc = NotificationCenter.default

        // 1. Backstop when an episode reaches end while screen is locked
        nc.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let finishedItem = note.object as? AVPlayerItem else { return }
            let finishedID = ObjectIdentifier(finishedItem)
            Task { @MainActor in
                guard let self else { return }

                // If CoreMedia's native currentItem KVO already promoted the next episode, we're done!
                guard let curItem = self.currentPlayerItem,
                      ObjectIdentifier(curItem) == finishedID else { return }

                if let finishedEp = self.activeEpisode {
                    self.markEpisodeCompleted(finishedEp.driveId)
                }
                if self.sleepTimer == .endOfEpisode {
                    self.sleepTimer = .off
                    self.pause(byUser: true)
                    return
                }
                guard self.autoNextEnabled, let nextEp = self.upNextEpisode ?? self.computeAdjacentEpisode(offset: 1) else {
                    self.pause(byUser: true)
                    return
                }

                self.beginTransitionBackgroundTask()

                // If the episode just finished and our 2.0s silent spacer is right behind it, enter the spacer cleanly!
                if !self.spacerItemIDs.contains(finishedID),
                   let spacer = self.queuedSpacerItem {
                    if self.queuePlayer.currentItem === spacer {
                        self.handleNativeQueueAdvance(to: spacer)
                        return
                    }
                    if self.queuePlayer.items().contains(where: { $0 === spacer }) {
                        self.queuePlayer.defaultRate = self.playbackRate
                        self.queuePlayer.advanceToNextItem()
                        if self.queuePlayer.currentItem === spacer {
                            self.handleNativeQueueAdvance(to: spacer)
                            return
                        }
                    }
                }

                // Check if AVQueuePlayer already moved or has our healthy queued next episode right behind `finishedItem`
                if let queuedItem = self.queuedNextPlayerItem, queuedItem.status != .failed {
                    if self.queuePlayer.currentItem === queuedItem {
                        self.handleNativeQueueAdvance(to: queuedItem)
                        return
                    }
                    if self.queuePlayer.items().contains(where: { $0 === queuedItem }) {
                        self.queuePlayer.defaultRate = self.playbackRate
                        self.queuePlayer.advanceToNextItem()
                        if self.queuePlayer.currentItem === queuedItem {
                            self.handleNativeQueueAdvance(to: queuedItem)
                            return
                        }
                    }
                }

                // Last-resort fallback: load a fresh item under active background task protection
                self.loadEpisode(nextEp, autoPlay: true)
            }
        }

        // 2. Failed-to-play-to-end (e.g. cellular drop or expired stream token near end of episode)
        nc.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let failedItem = note.object as? AVPlayerItem else { return }
            let failedID = ObjectIdentifier(failedItem)
            Task { @MainActor in
                guard let self,
                      let curItem = self.currentPlayerItem,
                      ObjectIdentifier(curItem) == failedID else { return }
                let remaining = self.duration - self.currentTime
                if remaining <= 25 && self.autoNextEnabled && !self.explicitlyPausedByUser,
                   let nextEp = self.upNextEpisode ?? self.computeAdjacentEpisode(offset: 1) {
                    if let curEp = self.activeEpisode {
                        self.markEpisodeCompleted(curEp.driveId)
                    }
                    self.loadEpisode(nextEp, autoPlay: true)
                } else {
                    self.handleActiveItemFailure()
                }
            }
        }

        // 3. Playback stalled mid-stream on rural/windy roads: auto-recover without picking up the phone
        nc.addObserver(forName: .AVPlayerItemPlaybackStalled, object: nil, queue: .main) { [weak self] note in
            guard let stalledItem = note.object as? AVPlayerItem else { return }
            let stalledID = ObjectIdentifier(stalledItem)
            Task { @MainActor in
                guard let self,
                      !self.explicitlyPausedByUser,
                      let curItem = self.currentPlayerItem,
                      ObjectIdentifier(curItem) == stalledID else { return }
                self.beginTransitionBackgroundTask()
                self.stallRecoveryTask?.cancel()
                self.stallRecoveryTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        guard let self, !self.explicitlyPausedByUser else { return }
                        if self.queuePlayer.timeControlStatus != .playing {
                            self.queuePlayer.defaultRate = self.playbackRate
                            self.queuePlayer.play()
                        }
                    }
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        guard let self, !self.explicitlyPausedByUser,
                              self.queuePlayer.timeControlStatus != .playing,
                              let ep = self.activeEpisode else { return }
                        // Still stalled after 9s (likely expired 30-min GitHub JWT or dropped TCP socket) -> refresh URL seamlessly!
                        if let (freshItem, isLocal) = self.buildPlayerItem(for: ep, preferFreshRemote: true) {
                            self.replaceActiveItemPreservingQueue(with: freshItem, isLocal: isLocal, for: ep, resumeAt: self.currentTime)
                        }
                    }
                }
            }
        }

        // 4. Siri CarPlay Incoming Text Dictation, Phone Calls & Alarms
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            let typeVal = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optVal = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor in
                guard let self, let typeVal, let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.isPlaying || !self.explicitlyPausedByUser
                    self.interruptionStartedAt = Date()
                    self.isPlaying = false
                    self.saveCurrentPositionIfNeeded(force: true)
                    self.updateNowPlayingInfo()

                case .ended:
                    let options = AVAudioSession.InterruptionOptions(rawValue: optVal ?? 0)
                    let elapsed = self.interruptionStartedAt.map { Date().timeIntervalSince($0) } ?? 999
                    // Resume automatically if iOS sets `.shouldResume` OR if it was a brief (<3 min) Siri CarPlay text dictation!
                    let shouldAutoResume = !self.explicitlyPausedByUser
                        && self.wasPlayingBeforeInterruption
                        && (options.contains(.shouldResume) || elapsed < 180)
                    self.wasPlayingBeforeInterruption = false
                    self.interruptionStartedAt = nil
                    if shouldAutoResume {
                        // Smart 1.5-second rewind after Siri finishes reading a message so you catch the full sentence!
                        let rewindTarget = max(0, self.currentTime - 1.5)
                        self.seek(to: rewindTarget)
                        self.activateAndPlay()
                    }
                @unknown default:
                    break
                }
            }
        }

        // 5. AirPods Ear Detection / Car Ignition Off (`oldDeviceUnavailable`)
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            let reasonVal = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                guard let self,
                      let reasonVal,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal) else { return }
                if reason == .oldDeviceUnavailable {
                    // Cleanly pause & step back 2s so putting the AirPod back in / pressing Play loses nothing
                    let smartBack = max(0, self.currentTime - 2.0)
                    self.pause(byUser: false)
                    self.seek(to: smartBack)
                }
            }
        }

        // 6. App Moving to Background: persist exact timestamp
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.saveCurrentPositionIfNeeded(force: true)
            }
        }
    }

    // MARK: - Lock Screen, AirPods & CarPlay Steering-Wheel Controls

    private func configureRemoteCommands() {
        let rcc = MPRemoteCommandCenter.shared()

        rcc.playCommand.isEnabled = true
        rcc.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.play() }
            return .success
        }

        rcc.pauseCommand.isEnabled = true
        rcc.pauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.pause(byUser: true) }
            return .success
        }

        rcc.togglePlayPauseCommand.isEnabled = true
        rcc.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.togglePlayPause() }
            return .success
        }

        rcc.skipBackwardCommand.isEnabled = true
        rcc.skipBackwardCommand.preferredIntervals = [15]
        rcc.skipBackwardCommand.addTarget { [weak self] event in
            let delta = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in self?.skip(by: -delta) }
            return .success
        }

        rcc.skipForwardCommand.isEnabled = true
        rcc.skipForwardCommand.preferredIntervals = [30]
        rcc.skipForwardCommand.addTarget { [weak self] event in
            let delta = (event as? MPSkipIntervalCommandEvent)?.interval ?? 30
            Task { @MainActor in self?.skip(by: delta) }
            return .success
        }

        rcc.nextTrackCommand.isEnabled = true
        rcc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNextEpisode() }
            return .success
        }

        rcc.previousTrackCommand.isEnabled = true
        rcc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPreviousEpisode() }
            return .success
        }

        rcc.changePlaybackPositionCommand.isEnabled = true
        rcc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }

        rcc.changePlaybackRateCommand.isEnabled = true
        rcc.changePlaybackRateCommand.supportedPlaybackRates = Self.supportedSpeeds.map { NSNumber(value: $0) }
        rcc.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let rateEvent = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.playbackRate = rateEvent.playbackRate }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let ep = activeEpisode else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: ep.splitTitle.headline,
            MPMediaItemPropertyArtist: ep.channelTitle,
            MPMediaItemPropertyAlbumTitle: "Deep Dive Podcast Network",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : Float(0.0),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: playbackRate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let artwork = cachedArtworkImage {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    private func loadLockScreenArtwork(for episode: PodcastEpisode) {
        guard let urlStr = episode.coverUrl, !urlStr.isEmpty else { return }
        if urlStr == cachedArtworkURLString, cachedArtworkImage != nil { return }
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let url = URL(string: urlStr),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let uiImage = UIImage(data: data) else { return }
            let art = MPMediaItemArtwork(boundsSize: uiImage.size) { _ in uiImage }
            await MainActor.run {
                self?.cachedArtworkURLString = urlStr
                self?.cachedArtworkImage = art
                self?.updateNowPlayingInfo()
            }
        }
    }

    // MARK: - Sleep Timer

    private func configureSleepTimer() {
        sleepCountdownTimer?.invalidate()
        sleepCountdownTimer = nil
        updateActionAtItemEnd()
        switch sleepTimer {
        case .off, .endOfEpisode:
            sleepRemainingSeconds = nil
            syncQueuedUpNextItem()
        case .m15:
            startSleepCountdown(minutes: 15)
        case .m30:
            startSleepCountdown(minutes: 30)
        case .m45:
            startSleepCountdown(minutes: 45)
        }
    }

    private func startSleepCountdown(minutes: Int) {
        sleepRemainingSeconds = minutes * 60
        sleepCountdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, let rem = self.sleepRemainingSeconds else { return }
                if rem <= 1 {
                    self.sleepTimer = .off
                    self.pause(byUser: true)
                } else {
                    self.sleepRemainingSeconds = rem - 1
                }
            }
        }
    }
}
