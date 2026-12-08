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
            if isPlaying {
                queuePlayer.rate = playbackRate
            }
            updateNowPlayingInfo()
        }
    }

    @Published var autoNextEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoNextEnabled, forKey: "resonance_autonext_v1")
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
    private var queuedNextPlayerItem: AVPlayerItem?
    private var queuedNextDriveId: String?

    private var timeObserverToken: Any?
    private var itemStatusCancellable: AnyCancellable?
    private var timeControlCancellable: AnyCancellable?
    private var sleepCountdownTimer: Timer?
    private var prebufferTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var cachedArtworkImage: MPMediaItemArtwork?
    private var cachedArtworkURLString: String?

    // Interruption & CarPlay Siri Dictation State
    private var explicitlyPausedByUser: Bool = false
    private var wasPlayingBeforeInterruption: Bool = false
    private var interruptionStartedAt: Date?
    private var lastSavedTimestamp: Double = 0
    private var countedCompletionForId: String?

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
        queuePlayer.actionAtItemEnd = .advance
        queuePlayer.defaultRate = playbackRate

        configureAudioSession()
        configureRemoteCommands()
        registerSystemNotifications()
        attachPeriodicTimeObserver()
    }

    // MARK: - Audio Session (Background Audio + CarPlay Spoken-Audio Pause/Resume)

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // `.spokenAudio` + `.longFormAudio` gives true Apple Podcasts / Overcast OS behavior:
            // - CarPlay Maps navigation prompts pause the podcast briefly instead of ducking over speech.
            // - Siri CarPlay incoming text-message dictation sends clean Interruption notifications while locked.
            try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio, options: [])
        } catch {
            // Fallback without route-sharing policy if sideloaded under a free personal Apple ID provisioning profile
            try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        }
        try? session.setActive(true)
    }

    // MARK: - Queue & Playback Control

    func setPlaylistContext(_ episodes: [PodcastEpisode]) {
        self.playlistContext = episodes
        recomputeUpNext()
    }

    func loadEpisode(_ episode: PodcastEpisode, playlist: [PodcastEpisode]? = nil, autoPlay: Bool = true) {
        if let playlist, !playlist.isEmpty {
            self.playlistContext = playlist
        }
        saveCurrentPositionIfNeeded()

        errorBanner = nil
        resumedBannerTime = nil
        countedCompletionForId = nil
        lastSavedTimestamp = 0

        activeEpisode = episode
        duration = max(60, episode.durationSeconds)

        let savedSec = savedPosition(for: episode.driveId)
        let shouldRestore = savedSec > 5 && savedSec < (duration - 15)
        currentTime = shouldRestore ? savedSec : 0
        if shouldRestore {
            resumedBannerTime = savedSec
        }

        guard let item = buildPlayerItem(for: episode) else {
            errorBanner = "Unable to resolve audio URL for this episode."
            return
        }

        queuePlayer.removeAllItems()
        currentPlayerItem = item
        queuedNextPlayerItem = nil
        queuedNextDriveId = nil
        queuePlayer.insert(item, after: nil)

        observeActiveItem(item, initialSeekSeconds: shouldRestore ? savedSec : nil, autoPlay: autoPlay)
        recomputeUpNext()
        loadLockScreenArtwork(for: episode)
        updateNowPlayingInfo()

        if autoPlay {
            explicitlyPausedByUser = false
            activateAndPlay()
        } else {
            explicitlyPausedByUser = true
            isPlaying = false
            updateNowPlayingInfo()
        }
    }

    func togglePlayPause() {
        if isPlaying {
            pause(byUser: true)
        } else {
            play()
        }
    }

    func play() {
        guard activeEpisode != nil else { return }
        explicitlyPausedByUser = false
        wasPlayingBeforeInterruption = false
        activateAndPlay()
    }

    func pause(byUser: Bool = true) {
        if byUser {
            explicitlyPausedByUser = true
            wasPlayingBeforeInterruption = false
        }
        queuePlayer.pause()
        isPlaying = false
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
        if let next = computeAdjacentEpisode(offset: 1) {
            loadEpisode(next, autoPlay: true)
        }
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
        configureAudioSession()
        queuePlayer.defaultRate = playbackRate
        queuePlayer.playImmediately(atRate: playbackRate)
        isPlaying = true
        updateNowPlayingInfo()
    }

    private func buildPlayerItem(for episode: PodcastEpisode) -> AVPlayerItem? {
        if let localURL = OfflineStore.shared.playableLocalFileURL(for: episode.driveId) {
            let asset = AVURLAsset(url: localURL)
            let item = AVPlayerItem(asset: asset)
            item.audioTimePitchAlgorithm = .timeDomain
            return item
        }
        guard let remoteURL = episode.primaryRemoteStreamURL else { return nil }
        let asset = AVURLAsset(url: remoteURL)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        item.preferredForwardBufferDuration = 120
        return item
    }

    private func observeActiveItem(_ item: AVPlayerItem, initialSeekSeconds: Double?, autoPlay: Bool) {
        itemStatusCancellable?.cancel()
        isBuffering = true

        itemStatusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    self.isBuffering = false
                    let assetSeconds = item.asset.duration.seconds
                    if assetSeconds.isFinite && assetSeconds > 30 {
                        self.duration = assetSeconds
                    }
                    if let seekSec = initialSeekSeconds, seekSec > 3 {
                        let cm = CMTime(seconds: seekSec, preferredTimescale: 600)
                        self.queuePlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    if autoPlay && !self.explicitlyPausedByUser {
                        self.queuePlayer.playImmediately(atRate: self.playbackRate)
                        self.isPlaying = true
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    self.isBuffering = false
                    self.handleActiveItemFailure()
                case .unknown:
                    self.isBuffering = true
                @unknown default:
                    break
                }
            }

        timeControlCancellable?.cancel()
        timeControlCancellable = queuePlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] tcStatus in
                guard let self else { return }
                switch tcStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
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

    private func handleActiveItemFailure() {
        guard let ep = activeEpisode,
              let fallbackURL = URL(string: ep.fallbackStreamUrl) else {
            errorBanner = "Stream interrupted — check signal or tap Offline to save onto iPhone."
            isPlaying = false
            return
        }
        let item = AVPlayerItem(url: fallbackURL)
        item.audioTimePitchAlgorithm = .timeDomain
        let resumeAt = currentTime
        queuePlayer.removeAllItems()
        currentPlayerItem = item
        queuePlayer.insert(item, after: nil)
        observeActiveItem(item, initialSeekSeconds: resumeAt > 3 ? resumeAt : nil, autoPlay: !explicitlyPausedByUser)
        syncQueuedUpNextItem()
    }

    private func recomputeUpNext() {
        let next = computeAdjacentEpisode(offset: 1)
        upNextEpisode = next
        syncQueuedUpNextItem()
    }

    private func computeAdjacentEpisode(offset: Int) -> PodcastEpisode? {
        let list = playlistContext.isEmpty ? CatalogService.shared.episodes : playlistContext
        guard !list.isEmpty else { return nil }
        guard let cur = activeEpisode,
              let idx = list.firstIndex(where: { $0.driveId == cur.driveId }) else {
            return list.first
        }
        let nextIdx = (idx + offset + list.count) % list.count
        let candidate = list[nextIdx]
        return candidate.driveId == cur.driveId ? nil : candidate
    }

    private func syncQueuedUpNextItem() {
        prebufferTask?.cancel()
        if let queued = queuedNextPlayerItem {
            queuePlayer.remove(queued)
            queuedNextPlayerItem = nil
            queuedNextDriveId = nil
        }

        guard autoNextEnabled, sleepTimer != .endOfEpisode, let nextEp = upNextEpisode else {
            isUpNextPrebuffered = false
            return
        }

        isUpNextPrebuffered = OfflineStore.shared.playableLocalFileURL(for: nextEp.driveId) != nil
        if let nextItem = buildPlayerItem(for: nextEp), let curItem = currentPlayerItem {
            if queuePlayer.canInsert(nextItem, after: curItem) {
                queuePlayer.insert(nextItem, after: curItem)
                queuedNextPlayerItem = nextItem
                queuedNextDriveId = nextEp.driveId
            }
        }

        // Pre-download next episode onto local flash storage so locked-screen transition is 0.00s & cellular-independent!
        if !isUpNextPrebuffered {
            prebufferTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                if let localFile = await OfflineStore.shared.prebufferForUpNext(nextEp) {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        guard let self, self.upNextEpisode?.driveId == nextEp.driveId else { return }
                        self.isUpNextPrebuffered = true
                        // Upgrade queued AVPlayerItem to local file:// URL so it never touches cellular or expired 302 tokens!
                        if let oldQueued = self.queuedNextPlayerItem {
                            self.queuePlayer.remove(oldQueued)
                        }
                        let localItem = AVPlayerItem(url: localFile)
                        localItem.audioTimePitchAlgorithm = .timeDomain
                        if let cur = self.currentPlayerItem, self.queuePlayer.canInsert(localItem, after: cur) {
                            self.queuePlayer.insert(localItem, after: cur)
                            self.queuedNextPlayerItem = localItem
                            self.queuedNextDriveId = nextEp.driveId
                        }
                    }
                }
            }
        }
    }

    // MARK: - Periodic Observer & Track-End Auto-Advance

    private func attachPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = queuePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                guard let self, let ep = self.activeEpisode else { return }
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

    // MARK: - System Notifications: Siri Car-Dictation Resume, Earbud Removal & Gapless Item End

    private func registerSystemNotifications() {
        let nc = NotificationCenter.default

        // 1. Gapless background transition when an episode finishes while iPhone screen is locked
        nc.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let finishedItem = note.object as? AVPlayerItem else { return }
            let finishedID = ObjectIdentifier(finishedItem)
            Task { @MainActor in
                guard let self,
                      let curItem = self.currentPlayerItem,
                      ObjectIdentifier(curItem) == finishedID else { return }
                if let finishedEp = self.activeEpisode {
                    self.markEpisodeCompleted(finishedEp.driveId)
                }
                if self.sleepTimer == .endOfEpisode {
                    self.sleepTimer = .off
                    self.pause(byUser: true)
                    return
                }
                guard self.autoNextEnabled, let nextEp = self.upNextEpisode else {
                    self.pause(byUser: true)
                    return
                }

                // If AVQueuePlayer already advanced to our pre-queued item natively in CoreMedia, promote it in 0ms!
                if let queuedItem = self.queuedNextPlayerItem, self.queuePlayer.currentItem === queuedItem {
                    self.currentPlayerItem = queuedItem
                    self.queuedNextPlayerItem = nil
                    self.queuedNextDriveId = nil
                    self.activeEpisode = nextEp
                    self.currentTime = 0
                    self.duration = max(60, nextEp.durationSeconds)
                    self.countedCompletionForId = nil
                    self.resumedBannerTime = nil
                    self.observeActiveItem(queuedItem, initialSeekSeconds: nil, autoPlay: true)
                    self.queuePlayer.playImmediately(atRate: self.playbackRate)
                    self.recomputeUpNext()
                    self.loadLockScreenArtwork(for: nextEp)
                    self.updateNowPlayingInfo()
                } else {
                    self.loadEpisode(nextEp, autoPlay: true)
                }
            }
        }

        // 2. Siri CarPlay Incoming Text Dictation, Phone Calls & Alarms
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

        // 3. AirPods Ear Detection / Car Ignition Off (`oldDeviceUnavailable`)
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

        // 4. App Moving to Background: persist exact timestamp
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
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.podcast.rawValue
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
