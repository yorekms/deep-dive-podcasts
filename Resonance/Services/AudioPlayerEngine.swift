import AVFoundation
import Combine
import Foundation
import MediaPlayer
import Network
import UIKit

/// Isolated observable clock so ticking playback seconds ONLY redraws the scrubber/mini-player
/// instead of re-evaluating the entire RootContentView + 2,000-episode catalog every second.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 2400
}

@MainActor
final class AudioPlayerEngine: ObservableObject {
    static let shared = AudioPlayerEngine()
    static let supportedSpeeds: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    static let quickSpeedPresets: [Float] = [0.8, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5]
    static let skipBackwardOptions: [Int] = [10, 15, 30, 45]
    static let skipForwardOptions: [Int] = [15, 30, 45, 60]
    static let interEpisodePauseOptions: [Double] = [0.0, 1.0, 2.0, 3.0, 5.0]

    enum SleepTimerOption: String, CaseIterable, Identifiable {
        case off = "Off"
        case m5 = "5m"
        case m10 = "10m"
        case m15 = "15m"
        case m30 = "30m"
        case m45 = "45m"
        case m60 = "60m"
        case endOfEpisode = "End of Episode"
        var id: String { rawValue }

        var minutes: Int? {
            switch self {
            case .m5: return 5
            case .m10: return 10
            case .m15: return 15
            case .m30: return 30
            case .m45: return 45
            case .m60: return 60
            case .off, .endOfEpisode: return nil
            }
        }
    }

    let clock = PlaybackClock()

    @Published private(set) var activeEpisode: PodcastEpisode?
    @Published private(set) var upNextEpisode: PodcastEpisode?
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false
    @Published private(set) var isUpNextPrebuffered: Bool = false
    @Published private(set) var resumedBannerTime: Double?
    @Published private(set) var errorBanner: String?

    var currentTime: Double {
        get { clock.currentTime }
        set { clock.currentTime = newValue }
    }

    var duration: Double {
        get { clock.duration }
        set { clock.duration = newValue }
    }

    @Published var playbackRate: Float {
        didSet {
            let clamped = max(0.5, min(3.0, (playbackRate * 20).rounded() / 20))
            if abs(clamped - playbackRate) > 0.001 {
                playbackRate = clamped
                return
            }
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

    @Published var skipListenedEnabled: Bool {
        didSet {
            UserDefaults.standard.set(skipListenedEnabled, forKey: "resonance_skip_listened_v1")
            recomputeUpNextIfNeededAfterQueueEdit()
        }
    }

    @Published var skipBackwardSeconds: Int {
        didSet {
            UserDefaults.standard.set(skipBackwardSeconds, forKey: "resonance_skip_back_v1")
            MPRemoteCommandCenter.shared().skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBackwardSeconds)]
        }
    }

    @Published var skipForwardSeconds: Int {
        didSet {
            UserDefaults.standard.set(skipForwardSeconds, forKey: "resonance_skip_fwd_v1")
            MPRemoteCommandCenter.shared().skipForwardCommand.preferredIntervals = [NSNumber(value: skipForwardSeconds)]
        }
    }

    @Published var interEpisodePauseSeconds: Double {
        didSet {
            UserDefaults.standard.set(interEpisodePauseSeconds, forKey: "resonance_pause_gap_v1")
            syncQueuedUpNextItem()
        }
    }

    @Published var smartResumeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(smartResumeEnabled, forKey: "resonance_smart_resume_v1")
        }
    }

    @Published var autoDeletePlayedDownloads: Bool {
        didSet {
            UserDefaults.standard.set(autoDeletePlayedDownloads, forKey: "resonance_autodelete_dl_v1")
        }
    }

    @Published var sleepTimer: SleepTimerOption = .off {
        didSet { configureSleepTimer() }
    }
    @Published private(set) var sleepRemainingSeconds: Int?
    @Published private(set) var progressRevision: Int = 0
    @Published private(set) var favoriteDriveIds: Set<String> = []
    @Published private(set) var recentHistory: [ListeningHistoryEntry] = []
    @Published private(set) var manualQueue: [PodcastEpisode] = []
    @Published private(set) var savedMoments: [AudioMoment] = []

    private var didHydrateManualQueue: Bool = false

    var isCellularOrConstrained: Bool {
        isOnExpensiveNetwork
    }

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
    private var boundaryObserverToken: Any?
    private var currentItemCancellable: AnyCancellable?
    private var itemStatusCancellable: AnyCancellable?
    private var timeControlCancellable: AnyCancellable?
    private var sleepCountdownTimer: Timer?
    private var sleepTargetDate: Date?
    private var pausedSleepRemainingSeconds: TimeInterval?
    private var sleepFireWorkItem: DispatchWorkItem?
    private var sleepFadeTask: Task<Void, Never>?
    private var prebufferTask: Task<Void, Never>?
    private var stallRecoveryTask: Task<Void, Never>?
    private var startupWatchdogTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var cachedArtworkImage: MPMediaItemArtwork?
    private var cachedArtworkURLString: String?

    // Power-Efficiency & Network Awareness State
    private let pathMonitor = NWPathMonitor()
    private var isOnExpensiveNetwork: Bool = false
    private var isAppInForeground: Bool = true
    private var playCountCache: [String: Int] = [:]
    private var savedPositionCache: [String: Double] = [:]
    private var lastPausedAt: Date?
    private var pendingAutoDeleteDriveIds: Set<String> = []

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
        self.playbackRate = (savedSpeed >= 0.5 && savedSpeed <= 3.0) ? savedSpeed : 1.0
        if defaults.object(forKey: "resonance_autonext_v1") == nil {
            self.autoNextEnabled = true
        } else {
            self.autoNextEnabled = defaults.bool(forKey: "resonance_autonext_v1")
        }
        if defaults.object(forKey: "resonance_skip_listened_v1") == nil {
            self.skipListenedEnabled = true
        } else {
            self.skipListenedEnabled = defaults.bool(forKey: "resonance_skip_listened_v1")
        }
        let savedBack = defaults.integer(forKey: "resonance_skip_back_v1")
        self.skipBackwardSeconds = Self.skipBackwardOptions.contains(savedBack) ? savedBack : 15
        let savedFwd = defaults.integer(forKey: "resonance_skip_fwd_v1")
        self.skipForwardSeconds = Self.skipForwardOptions.contains(savedFwd) ? savedFwd : 30
        if defaults.object(forKey: "resonance_pause_gap_v1") == nil {
            self.interEpisodePauseSeconds = 2.0
        } else {
            let savedGap = defaults.double(forKey: "resonance_pause_gap_v1")
            self.interEpisodePauseSeconds = max(0.0, min(5.0, savedGap))
        }
        if defaults.object(forKey: "resonance_smart_resume_v1") == nil {
            self.smartResumeEnabled = true
        } else {
            self.smartResumeEnabled = defaults.bool(forKey: "resonance_smart_resume_v1")
        }
        self.autoDeletePlayedDownloads = defaults.bool(forKey: "resonance_autodelete_dl_v1")

        isAppInForeground = (UIApplication.shared.applicationState != .background)
        hydrateProgressCaches()
        hydrateLibraryCaches()
        startNetworkPathMonitor()

        queuePlayer.automaticallyWaitsToMinimizeStalling = true
        queuePlayer.defaultRate = playbackRate
        updateActionAtItemEnd()

        configureAudioSession(forceCategory: true)
        configureRemoteCommands()
        observeQueueCurrentItemAndTimeControl()
        registerSystemNotifications()
        if isAppInForeground {
            attachForegroundTimeObserver()
        }
    }

    private func hydrateProgressCaches() {
        for (key, value) in defaults.dictionaryRepresentation() {
            if key.hasPrefix("res_cnt_"), let count = value as? Int, count > 0 {
                let id = String(key.dropFirst("res_cnt_".count))
                playCountCache[id] = count
            } else if key.hasPrefix("res_pos_"), let sec = value as? Double, sec > 2 {
                let id = String(key.dropFirst("res_pos_".count))
                savedPositionCache[id] = sec
            }
        }
    }

    private func hydrateLibraryCaches() {
        if let favs = defaults.stringArray(forKey: "resonance_favorites_v1") {
            favoriteDriveIds = Set(favs)
        }
        if let histData = defaults.data(forKey: "resonance_history_v1"),
           let decoded = try? JSONDecoder().decode([ListeningHistoryEntry].self, from: histData) {
            recentHistory = decoded
        }
        if let momData = defaults.data(forKey: "resonance_moments_v1"),
           let decoded = try? JSONDecoder().decode([AudioMoment].self, from: momData) {
            savedMoments = decoded
        }
    }

    func hydrateManualQueue(from episodes: [PodcastEpisode]) {
        guard !didHydrateManualQueue, !episodes.isEmpty else { return }
        didHydrateManualQueue = true
        guard let ids = defaults.stringArray(forKey: "resonance_manual_queue_v1"), !ids.isEmpty else { return }
        let byId = Dictionary(uniqueKeysWithValues: episodes.map { ($0.driveId, $0) })
        let restored = ids.compactMap { byId[$0] }.filter { $0.driveId != activeEpisode?.driveId }
        if !restored.isEmpty {
            manualQueue = restored
            recomputeUpNextIfNeededAfterQueueEdit()
        }
    }

    private func startNetworkPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let expensive = path.isExpensive || path.isConstrained
            Task { @MainActor in
                self?.isOnExpensiveNetwork = expensive
            }
        }
        pathMonitor.start(queue: DispatchQueue.global(qos: .utility))
    }

    /// Reads exact live time directly from AVQueuePlayer (accurate even while the app is sleeping in background with periodic UI observer detached).
    private var livePlaybackTime: Double {
        if !isInInterEpisodePause, let cur = queuePlayer.currentItem, cur === currentPlayerItem {
            let sec = queuePlayer.currentTime().seconds
            if sec.isFinite && sec >= 0 {
                return sec
            }
        }
        return clock.currentTime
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

    func loadEpisode(_ episode: PodcastEpisode, playlist: [PodcastEpisode]? = nil, autoPlay: Bool = true, isAutoSkip: Bool = false, startAtSeconds: Double? = nil) {
        if let playlist, !playlist.isEmpty {
            self.playlistContext = playlist
        }
        let previousActiveId = activeEpisode?.driveId
        saveCurrentPositionIfNeeded()
        if let prevId = previousActiveId, prevId != episode.driveId {
            flushPendingAutoDeletes(excluding: episode.driveId)
        }
        consumeFromManualQueueIfFront(driveId: episode.driveId)
        stallRecoveryTask?.cancel()
        startupWatchdogTask?.cancel()
        prebufferTask?.cancel()
        cancelSleepFadeAndRestoreVolume()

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

        let targetInitialSeek: Double?
        if let explicitStart = startAtSeconds, explicitStart >= 0 {
            currentTime = min(duration, explicitStart)
            targetInitialSeek = explicitStart > 1 ? min(duration, explicitStart) : nil
        } else {
            let savedSec = savedPosition(for: episode.driveId)
            let shouldRestore = savedSec > 5 && savedSec < (duration - 15)
            currentTime = shouldRestore ? savedSec : 0
            if shouldRestore {
                resumedBannerTime = savedSec
            }
            targetInitialSeek = shouldRestore ? savedSec : nil
        }

        // On cold launch (`autoPlay == false`), populate the Player UI cleanly WITHOUT opening remote HTTP
        // streams or starting a 40 MB Up-Next pre-buffer download that starves the first podcast the user plays!
        if !autoPlay {
            explicitlyPausedByUser = true
            isPlaying = false
            isBuffering = false
            itemStatusCancellable?.cancel()
            removePreEndBoundaryObserver()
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

        observeActiveItem(item, initialSeekSeconds: targetInitialSeek)
        recordHistory(for: episode.driveId)
        recomputeUpNext()
        loadLockScreenArtwork(for: episode)
        activateAndPlay()
        resumeSleepTimerIfPaused()
        armStartupWatchdog(for: episode.driveId)
    }

    // MARK: - Explicit Up-Next Queue Management (Play Next / Add to Queue / Reorder / Remove)

    func playNext(_ episode: PodcastEpisode) {
        guard let cur = activeEpisode else {
            loadEpisode(episode, playlist: CatalogService.shared.episodes, autoPlay: true)
            return
        }
        guard cur.driveId != episode.driveId else { return }
        manualQueue.removeAll { $0.driveId == episode.driveId }
        manualQueue.insert(episode, at: 0)
        persistManualQueue()
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func addToQueueEnd(_ episode: PodcastEpisode) {
        guard let cur = activeEpisode else {
            loadEpisode(episode, playlist: CatalogService.shared.episodes, autoPlay: true)
            return
        }
        guard cur.driveId != episode.driveId else { return }
        manualQueue.removeAll { $0.driveId == episode.driveId }
        manualQueue.append(episode)
        persistManualQueue()
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func removeFromManualQueue(at offsets: IndexSet) {
        for idx in offsets.sorted(by: >) where manualQueue.indices.contains(idx) {
            manualQueue.remove(at: idx)
        }
        persistManualQueue()
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func removeFromManualQueue(driveId: String) {
        manualQueue.removeAll { $0.driveId == driveId }
        persistManualQueue()
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func moveInManualQueue(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().compactMap { manualQueue.indices.contains($0) ? manualQueue[$0] : nil }
        let removedBefore = source.filter { $0 < destination }.count
        for idx in source.sorted(by: >) where manualQueue.indices.contains(idx) {
            manualQueue.remove(at: idx)
        }
        let insertAt = max(0, min(manualQueue.count, destination - removedBefore))
        manualQueue.insert(contentsOf: moving, at: insertAt)
        persistManualQueue()
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func clearManualQueue() {
        guard !manualQueue.isEmpty else { return }
        manualQueue.removeAll()
        persistManualQueue()
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func jumpToQueuedEpisode(_ episode: PodcastEpisode) {
        manualQueue.removeAll { $0.driveId == episode.driveId }
        persistManualQueue()
        loadEpisode(episode, autoPlay: true)
    }

    func autoUpNextPreview(limit: Int = 12) -> [PodcastEpisode] {
        let primaryList = playlistContext.isEmpty ? CatalogService.shared.episodes : playlistContext
        guard !primaryList.isEmpty else { return [] }
        let excluded = Set(([activeEpisode?.driveId].compactMap { $0 }) + manualQueue.map(\.driveId))
        var result: [PodcastEpisode] = []
        result.reserveCapacity(limit)

        func shouldInclude(_ ep: PodcastEpisode, allowListened: Bool) -> Bool {
            guard !excluded.contains(ep.driveId) else { return false }
            if !allowListened && skipListenedEnabled && isListened(ep.driveId) {
                return false
            }
            return true
        }

        if let cur = activeEpisode, let idx = primaryList.firstIndex(where: { $0.driveId == cur.driveId }) {
            for offset in 1..<primaryList.count {
                let candidate = primaryList[(idx + offset) % primaryList.count]
                if shouldInclude(candidate, allowListened: false) {
                    result.append(candidate)
                    if result.count >= limit { return result }
                }
            }
        } else {
            for ep in primaryList where shouldInclude(ep, allowListened: false) {
                result.append(ep)
                if result.count >= limit { return result }
            }
        }

        if result.count < limit {
            let already = excluded.union(result.map(\.driveId))
            for ep in CatalogService.shared.episodes where !already.contains(ep.driveId) {
                if skipListenedEnabled && isListened(ep.driveId) { continue }
                result.append(ep)
                if result.count >= limit { break }
            }
        }

        if result.isEmpty && skipListenedEnabled {
            if let cur = activeEpisode, let idx = primaryList.firstIndex(where: { $0.driveId == cur.driveId }) {
                for offset in 1..<primaryList.count {
                    let candidate = primaryList[(idx + offset) % primaryList.count]
                    if shouldInclude(candidate, allowListened: true) {
                        result.append(candidate)
                        if result.count >= limit { break }
                    }
                }
            }
        }
        return result
    }

    private func consumeFromManualQueueIfFront(driveId: String) {
        if manualQueue.first?.driveId == driveId {
            manualQueue.removeFirst()
            persistManualQueue()
        }
    }

    private func persistManualQueue() {
        defaults.set(manualQueue.map(\.driveId), forKey: "resonance_manual_queue_v1")
    }

    private var lastWidgetFingerprint: String = ""

    private func recomputeUpNextIfNeededAfterQueueEdit() {
        let oldNextId = upNextEpisode?.driveId
        let newNext = computeAdjacentEpisode(offset: 1)
        upNextEpisode = newNext
        if oldNextId != newNext?.driveId {
            syncQueuedUpNextItem()
        }
        syncWidgetSnapshot(force: false)
    }

    // MARK: - Timestamped Audio Moments (Snipd-Style Highlights & Transcript Quotes)

    @discardableResult
    func captureMoment(
        for episode: PodcastEpisode,
        at timestamp: Double? = nil,
        speaker: String? = nil,
        excerpt: String? = nil,
        note: String? = nil
    ) -> AudioMoment {
        let sec = max(0, timestamp ?? livePlaybackTime)
        let moment = AudioMoment(
            id: UUID(),
            driveId: episode.driveId,
            episodeTitle: episode.splitTitle.headline,
            channelTitle: episode.channelTitle,
            timestampSeconds: sec,
            speaker: speaker,
            excerpt: excerpt,
            note: note,
            createdAt: Date()
        )
        savedMoments.insert(moment, at: 0)
        persistMoments()

        // If captured without an open transcript excerpt, quietly enrich with the matching transcript turn in background
        if excerpt == nil || excerpt?.isEmpty == true {
            let momentId = moment.id
            let driveId = episode.driveId
            Task { [weak self] in
                guard let doc = await CatalogService.shared.fetchTranscript(for: driveId),
                      let turns = doc.transcript, !turns.isEmpty else { return }
                let matched = turns.first(where: { sec >= $0.startTime && sec <= $0.endTime })
                    ?? turns.min(by: { abs($0.startTime - sec) < abs($1.startTime - sec) })
                guard let turn = matched, abs(turn.startTime - sec) <= 90 else { return }
                await MainActor.run {
                    guard let self, let idx = self.savedMoments.firstIndex(where: { $0.id == momentId }) else { return }
                    self.savedMoments[idx].speaker = turn.speaker
                    self.savedMoments[idx].excerpt = turn.text
                    self.persistMoments()
                }
            }
        }
        return moment
    }

    func updateMomentNote(id: UUID, note: String?) {
        guard let idx = savedMoments.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        savedMoments[idx].note = (trimmed?.isEmpty == true) ? nil : trimmed
        persistMoments()
    }

    func deleteMoment(id: UUID) {
        savedMoments.removeAll { $0.id == id }
        persistMoments()
    }

    func moments(for driveId: String) -> [AudioMoment] {
        savedMoments.filter { $0.driveId == driveId }
    }

    func jumpToMoment(_ moment: AudioMoment, catalog: CatalogService) {
        if activeEpisode?.driveId == moment.driveId {
            seek(to: moment.timestampSeconds)
            if !isPlaying { play() }
            return
        }
        if let ep = catalog.episodes.first(where: { $0.driveId == moment.driveId }) {
            loadEpisode(ep, playlist: catalog.episodes, autoPlay: true, startAtSeconds: moment.timestampSeconds)
        }
    }

    private func persistMoments() {
        if let data = try? JSONEncoder().encode(savedMoments) {
            defaults.set(data, forKey: "resonance_moments_v1")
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
        guard let ep = activeEpisode else { return }
        explicitlyPausedByUser = false
        wasPlayingBeforeInterruption = false
        consecutiveAutoSkipCount = 0
        cancelSleepFadeAndRestoreVolume()

        if isInInterEpisodePause {
            playNextEpisode()
            return
        }

        // Smart Resume: if paused for >= 5 minutes, gently rewind 3s so you catch the full sentence context.
        let pausedDuration = lastPausedAt.map { Date().timeIntervalSince($0) } ?? 0
        lastPausedAt = nil
        let shouldSmartRewind = smartResumeEnabled && pausedDuration >= 300 && livePlaybackTime > 5

        // If cold-launched lazily (currentPlayerItem == nil), failed, or paused >20 min on a remote GitHub 30-min JWT,
        // load a fresh AVPlayerItem cleanly so playback starts on the first tap without ever hanging on "Buffering...".
        let staleRemote = !currentItemIsLocal && (currentItemLoadedAt.map { Date().timeIntervalSince($0) > 1200 } ?? true)
        if currentPlayerItem == nil
            || queuePlayer.currentItem == nil
            || currentPlayerItem?.status == .failed
            || staleRemote {
            if shouldSmartRewind {
                let target = max(0, livePlaybackTime - 3.0)
                savePosition(target, for: ep.driveId)
            }
            loadEpisode(ep, autoPlay: true)
            return
        }

        if shouldSmartRewind {
            seek(to: max(0, livePlaybackTime - 3.0))
        }
        recordHistory(for: ep.driveId)
        activateAndPlay()
        resumeSleepTimerIfPaused()
        armStartupWatchdog(for: ep.driveId)
    }

    func pause(byUser: Bool = true) {
        if byUser {
            explicitlyPausedByUser = true
            wasPlayingBeforeInterruption = false
            lastPausedAt = Date()
        }
        cancelSleepFadeAndRestoreVolume()
        pauseSleepTimerIfRunning()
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
        let target = max(0, min(duration, livePlaybackTime + deltaSeconds))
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
        let liveSec = livePlaybackTime
        if liveSec > 5 && (liveSec >= duration * 0.88 || (duration - liveSec) <= 120) {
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
        if livePlaybackTime > 5 {
            seek(to: 0)
            return
        }
        if let prev = computeAdjacentEpisode(offset: -1) {
            loadEpisode(prev, autoPlay: true)
        }
    }

    // MARK: - Progress & Listen Count Persistence (In-Memory O(1) Cache + UserDefaults Backing)

    func savedPosition(for driveId: String) -> Double {
        savedPositionCache[driveId] ?? 0
    }

    func savePosition(_ seconds: Double, for driveId: String) {
        let wasInProgress = (savedPositionCache[driveId] ?? 0) > 5
        if seconds <= 2 {
            savedPositionCache.removeValue(forKey: driveId)
            defaults.removeObject(forKey: "res_pos_\(driveId)")
            if wasInProgress {
                progressRevision &+= 1
            }
        } else {
            savedPositionCache[driveId] = seconds
            defaults.set(seconds, forKey: "res_pos_\(driveId)")
            if !wasInProgress && seconds > 5 {
                progressRevision &+= 1
            }
        }
    }

    func playCount(for driveId: String) -> Int {
        playCountCache[driveId] ?? 0
    }

    func isListened(_ driveId: String) -> Bool {
        (playCountCache[driveId] ?? 0) > 0
    }

    func setPlayCount(_ count: Int, for driveId: String) {
        let clamped = max(0, count)
        let prev = playCountCache[driveId] ?? 0
        if clamped == 0 {
            playCountCache.removeValue(forKey: driveId)
            defaults.removeObject(forKey: "res_cnt_\(driveId)")
        } else {
            playCountCache[driveId] = clamped
            defaults.set(clamped, forKey: "res_cnt_\(driveId)")
            if prev == 0 {
                savedPositionCache.removeValue(forKey: driveId)
                defaults.removeObject(forKey: "res_pos_\(driveId)")
            }
        }
        progressRevision &+= 1
        recomputeUpNextIfNeededAfterQueueEdit()
    }

    func markListenedAndSkip(_ driveId: String) {
        let currentCount = playCount(for: driveId)
        setPlayCount(max(1, currentCount), for: driveId)
        if activeEpisode?.driveId == driveId {
            playNextEpisode()
        }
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
        if autoDeletePlayedDownloads && OfflineStore.shared.isSavedOffline(driveId) {
            if activeEpisode?.driveId == driveId {
                pendingAutoDeleteDriveIds.insert(driveId)
            } else {
                OfflineStore.shared.removeOfflineDownload(driveId: driveId)
            }
        }
    }

    private func flushPendingAutoDeletes(excluding keepDriveId: String?) {
        guard !pendingAutoDeleteDriveIds.isEmpty else { return }
        let toDelete = pendingAutoDeleteDriveIds.filter { $0 != keepDriveId }
        for id in toDelete {
            pendingAutoDeleteDriveIds.remove(id)
            if autoDeletePlayedDownloads && OfflineStore.shared.isSavedOffline(id) {
                OfflineStore.shared.removeOfflineDownload(driveId: id)
            }
        }
    }

    // MARK: - Favorites, History & In-Progress Library

    func isFavorite(_ driveId: String) -> Bool {
        favoriteDriveIds.contains(driveId)
    }

    func toggleFavorite(_ driveId: String) {
        if favoriteDriveIds.contains(driveId) {
            favoriteDriveIds.remove(driveId)
        } else {
            favoriteDriveIds.insert(driveId)
        }
        defaults.set(Array(favoriteDriveIds), forKey: "resonance_favorites_v1")
    }

    func recordHistory(for driveId: String) {
        let now = Date()
        if let first = recentHistory.first, first.driveId == driveId, now.timeIntervalSince(first.lastPlayedAt) < 60 {
            return
        }
        recentHistory.removeAll { $0.driveId == driveId }
        recentHistory.insert(ListeningHistoryEntry(driveId: driveId, lastPlayedAt: now), at: 0)
        if recentHistory.count > 100 {
            recentHistory = Array(recentHistory.prefix(100))
        }
        persistHistory()
    }

    func clearHistory() {
        recentHistory = []
        defaults.removeObject(forKey: "resonance_history_v1")
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(recentHistory) {
            defaults.set(data, forKey: "resonance_history_v1")
        }
    }

    var inProgressDriveIds: [String] {
        let historyOrder = Dictionary(uniqueKeysWithValues: recentHistory.enumerated().map { ($0.element.driveId, $0.offset) })
        let candidates = savedPositionCache.compactMap { (id, sec) -> (String, Double)? in
            guard sec > 5, !isListened(id) else { return nil }
            return (id, sec)
        }
        return candidates.sorted { a, b in
            let ia = historyOrder[a.0] ?? Int.max
            let ib = historyOrder[b.0] ?? Int.max
            if ia != ib { return ia < ib }
            return a.1 > b.1
        }.map(\.0)
    }

    func clearInProgress(for driveId: String) {
        savePosition(0, for: driveId)
        if activeEpisode?.driveId == driveId {
            resumedBannerTime = nil
        }
        progressRevision &+= 1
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
        // Use system automatic burst buffering (0) so iOS starts fast (~1s) and then downloads multi-minute chunks
        // in one burst — letting the 5G/LTE cellular modem sleep >90% of the time instead of waking every 10s!
        item.preferredForwardBufferDuration = 0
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
                    self.replaceActiveItemPreservingQueue(with: freshItem, isLocal: isLocal, for: ep, resumeAt: self.livePlaybackTime)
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
            removePreEndBoundaryObserver()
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
        consumeFromManualQueueIfFront(driveId: nextEp.driveId)
        flushPendingAutoDeletes(excluding: nextEp.driveId)
        recordHistory(for: nextEp.driveId)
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
                    self.installPreEndBoundaryObserver()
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
        let resumeAt = livePlaybackTime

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
        if offset == 1,
           let manualNext = manualQueue.first(where: { $0.driveId != activeEpisode?.driveId }) {
            return manualNext
        }

        let primaryList = playlistContext.isEmpty ? CatalogService.shared.episodes : playlistContext
        let shouldSkipPlayed = (offset > 0) && skipListenedEnabled

        if let cur = activeEpisode, primaryList.count > 1,
           let idx = primaryList.firstIndex(where: { $0.driveId == cur.driveId }) {
            if shouldSkipPlayed {
                for step in 1..<primaryList.count {
                    let nextIdx = (idx + step) % primaryList.count
                    let candidate = primaryList[nextIdx]
                    if candidate.driveId != cur.driveId && !isListened(candidate.driveId) {
                        return candidate
                    }
                }
            } else {
                let nextIdx = (idx + offset + primaryList.count) % primaryList.count
                let candidate = primaryList[nextIdx]
                if candidate.driveId != cur.driveId {
                    return candidate
                }
            }
        }

        // Fallback if playlistContext had only 1 episode or every episode in the current hub/filter was already listened:
        // continue seamlessly into the next unplayed episode so Auto-Next never replays listened episodes or stalls!
        let catalogAll = CatalogService.shared.episodes
        guard !catalogAll.isEmpty else { return nil }
        guard let cur = activeEpisode else {
            return shouldSkipPlayed
                ? (catalogAll.first(where: { !isListened($0.driveId) }) ?? catalogAll.first)
                : catalogAll.first
        }

        let sameHubUnplayed = catalogAll.first {
            $0.driveId != cur.driveId && $0.primaryHub == cur.primaryHub && !isListened($0.driveId)
        }
        if let sameHubUnplayed { return sameHubUnplayed }

        let anyUnplayed = catalogAll.first {
            $0.driveId != cur.driveId && !isListened($0.driveId)
        }
        if let anyUnplayed { return anyUnplayed }

        if primaryList.count > 1,
           let idx = primaryList.firstIndex(where: { $0.driveId == cur.driveId }) {
            let nextIdx = (idx + offset + primaryList.count) % primaryList.count
            if primaryList[nextIdx].driveId != cur.driveId {
                return primaryList[nextIdx]
            }
        }

        if let idx = catalogAll.firstIndex(where: { $0.driveId == cur.driveId }), catalogAll.count > 1 {
            let nextIdx = (idx + offset + catalogAll.count) % catalogAll.count
            return catalogAll[nextIdx]
        }
        return catalogAll.first { $0.driveId != cur.driveId }
    }

    private func insertUpNextWithSpacer(nextItem: AVPlayerItem, isLocal: Bool, nextEp: PodcastEpisode, after curItem: AVPlayerItem) {
        var anchor = curItem
        if interEpisodePauseSeconds >= 0.5,
           let silenceURL = OfflineStore.shared.interEpisodeSilenceURL(durationSeconds: interEpisodePauseSeconds) {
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

    private func shouldAllowDiskPrebuffer(remainingSeconds: Double) -> Bool {
        // On Low Power Mode + cellular, skip 40–118 MB disk pre-downloads and rely on the lightweight 90s fresh-JWT queue item.
        if isOnExpensiveNetwork && ProcessInfo.processInfo.isLowPowerModeEnabled {
            return false
        }
        // On Wi-Fi, pre-buffer Up Next cleanly after steady playback.
        if !isOnExpensiveNetwork {
            return true
        }
        // On 5G/LTE cellular, wait until the last ~5.5 minutes so skipping episodes never burns cellular battery downloading unwatched files.
        return remainingSeconds <= 330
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

        let remaining = max(0, duration - livePlaybackTime)
        if !isUpNextPrebuffered && currentlyFlowing && shouldAllowDiskPrebuffer(remainingSeconds: remaining) {
            let delayNs: UInt64 = isOnExpensiveNetwork ? 2_000_000_000 : 15_000_000_000
            startPrebufferTask(for: nextEp, initialDelayNs: delayNs)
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
        let remaining = max(0, duration - livePlaybackTime)
        if !isUpNextPrebuffered && prebufferTask == nil && shouldAllowDiskPrebuffer(remainingSeconds: remaining) {
            let delayNs: UInt64 = isOnExpensiveNetwork ? 2_000_000_000 : 15_000_000_000
            startPrebufferTask(for: nextEp, initialDelayNs: delayNs)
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
                        } else if !self.isInInterEpisodePause,
                                  self.interEpisodePauseSeconds >= 0.5,
                                  let silenceURL = OfflineStore.shared.interEpisodeSilenceURL(durationSeconds: self.interEpisodePauseSeconds) {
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

    // MARK: - Foreground-Only Time Observer & Low-Power Background Boundary Guard

    private func attachForegroundTimeObserver() {
        guard timeObserverToken == nil else { return }
        // 1.0s foreground-only tick (half the work of 0.5s, and COMPLETELY detached when locked/backgrounded!)
        let interval = CMTime(seconds: 1.0, preferredTimescale: 600)
        timeObserverToken = queuePlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                guard let self, self.isAppInForeground, !self.isInInterEpisodePause, let ep = self.activeEpisode else { return }
                let sec = cmTime.seconds
                guard sec.isFinite && sec >= 0 else { return }
                self.clock.currentTime = sec
                // Persist position every 15s (plus on pause/seek/background) instead of hammering UserDefaults every 4s
                if abs(sec - self.lastSavedTimestamp) >= 15.0 {
                    self.lastSavedTimestamp = sec
                    self.savePosition(sec, for: ep.driveId)
                }
                if self.duration > 60 && sec > 10 && (sec >= self.duration * 0.90 || (self.duration - sec) <= 90) {
                    self.markEpisodeCompleted(ep.driveId)
                }
            }
        }
    }

    private func detachForegroundTimeObserver() {
        if let token = timeObserverToken {
            queuePlayer.removeTimeObserver(token)
            timeObserverToken = nil
        }
    }

    private func removePreEndBoundaryObserver() {
        if let token = boundaryObserverToken {
            queuePlayer.removeTimeObserver(token)
            boundaryObserverToken = nil
        }
    }

    /// Installs just TWO lightweight CoreMedia boundary triggers per episode (`-5 min` and `-90 sec`)
    /// so locked-screen playback sleeps in Apple's ultra-low-power hardware audio mode (~2 wakes/episode vs 7,200/hr)
    /// while still pre-buffering Up Next and refreshing 30-min GitHub JWTs reliably before Auto-Next!
    private func installPreEndBoundaryObserver() {
        removePreEndBoundaryObserver()
        let dur = duration
        guard dur > 40 else { return }

        var triggerSeconds: [Double] = []
        if dur > 360 {
            triggerSeconds.append(dur - 300) // 5 minutes before end: pre-buffer Up Next (even on cellular!)
        }
        let jwtGuardTime = max(15, dur - 90) // 90 seconds before end: completion + fresh 30-min JWT guard
        if !triggerSeconds.contains(where: { abs($0 - jwtGuardTime) < 15 }) {
            triggerSeconds.append(jwtGuardTime)
        }
        let times = triggerSeconds.map { NSValue(time: CMTime(seconds: $0, preferredTimescale: 600)) }
        guard !times.isEmpty else { return }

        boundaryObserverToken = queuePlayer.addBoundaryTimeObserver(forTimes: times, queue: .main) { [weak self] in
            Task { @MainActor in
                self?.handlePreEndBoundaryWake()
            }
        }
    }

    private func handlePreEndBoundaryWake() {
        guard !isInInterEpisodePause, let ep = activeEpisode else { return }
        let sec = livePlaybackTime
        let remaining = max(0, duration - sec)

        if duration > 60 && sec > 10 && (sec >= duration * 0.90 || remaining <= 95) {
            markEpisodeCompleted(ep.driveId)
        }

        guard autoNextEnabled, sleepTimer != .endOfEpisode else { return }
        if upNextEpisode == nil {
            recomputeUpNext()
            return
        }
        guard let nextEp = upNextEpisode else { return }

        // At ~5 minutes before end: pre-buffer Up Next onto local flash if not already local (and not blocked by Low Power Mode + cellular)
        if !queuedNextIsLocal && prebufferTask == nil && shouldAllowDiskPrebuffer(remainingSeconds: remaining) {
            startPrebufferTask(for: nextEp, initialDelayNs: 0)
        }

        // Within ~2 minutes of episode end: ensure queued remote item has a fresh (<15 min) GitHub JWT!
        if remaining <= 125 && remaining > 4 && !queuedNextIsLocal {
            let age = queuedNextInsertedAt.map { Date().timeIntervalSince($0) } ?? 9999
            let needsRefresh = queuedNextPlayerItem == nil
                || queuedNextPlayerItem?.status == .failed
                || age > 900
            if needsRefresh {
                syncQueuedUpNextItem(forceFreshRemote: false)
            }
        }
    }

    private func saveCurrentPositionIfNeeded(force: Bool = false) {
        let liveSec = livePlaybackTime
        guard let ep = activeEpisode, liveSec > 3 else { return }
        if force || abs(liveSec - lastSavedTimestamp) >= 5.0 {
            lastSavedTimestamp = liveSec
            clock.currentTime = liveSec
            savePosition(liveSec, for: ep.driveId)
            if force {
                progressRevision &+= 1
            }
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
                let remaining = self.duration - self.livePlaybackTime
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
                            self.replaceActiveItemPreservingQueue(with: freshItem, isLocal: isLocal, for: ep, resumeAt: self.livePlaybackTime)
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
                        let rewindTarget = max(0, self.livePlaybackTime - 1.5)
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
                    let smartBack = max(0, self.livePlaybackTime - 2.0)
                    self.pause(byUser: false)
                    self.seek(to: smartBack)
                }
            }
        }

        // 6. App Lifecycle: detach periodic UI observer in background so iOS enters ultra-low-power hardware audio sleep!
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.saveCurrentPositionIfNeeded(force: true)
            }
        }
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isAppInForeground = false
                self.saveCurrentPositionIfNeeded(force: true)
                self.detachForegroundTimeObserver()
                self.detachSleepDisplayTimer()
                self.updateNowPlayingInfo()
            }
        }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isAppInForeground = true
                self.clock.currentTime = self.livePlaybackTime
                self.attachForegroundTimeObserver()
                self.refreshSleepDisplayTimer()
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
        rcc.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBackwardSeconds)]
        rcc.skipBackwardCommand.addTarget { [weak self] event in
            let eventInterval = (event as? MPSkipIntervalCommandEvent)?.interval
            Task { @MainActor in
                guard let self else { return }
                let delta = eventInterval ?? Double(self.skipBackwardSeconds)
                self.skip(by: -delta)
            }
            return .success
        }

        rcc.skipForwardCommand.isEnabled = true
        rcc.skipForwardCommand.preferredIntervals = [NSNumber(value: skipForwardSeconds)]
        rcc.skipForwardCommand.addTarget { [weak self] event in
            let eventInterval = (event as? MPSkipIntervalCommandEvent)?.interval
            Task { @MainActor in
                guard let self else { return }
                let delta = eventInterval ?? Double(self.skipForwardSeconds)
                self.skip(by: delta)
            }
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
        let liveSec = livePlaybackTime
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: ep.splitTitle.headline,
            MPMediaItemPropertyArtist: ep.channelTitle,
            MPMediaItemPropertyAlbumTitle: "Deep Dive Podcast Network",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: liveSec,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : Float(0.0),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: playbackRate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let artwork = cachedArtworkImage {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        syncWidgetSnapshot(force: false)
    }

    func syncWidgetSnapshot(force: Bool = false) {
        let catalog = CatalogService.shared
        let liveSec = livePlaybackTime
        let activeSummary: WidgetEpisodeSummary? = activeEpisode.map { ep in
            WidgetEpisodeSummary(
                driveId: ep.driveId,
                title: ep.splitTitle.headline,
                channelTitle: ep.channelTitle,
                primaryHub: ep.primaryHub,
                accentHex: ep.accentHex,
                durationSeconds: duration > 0 ? duration : ep.durationSeconds,
                hasVideo: catalog.hasVideo(for: ep),
                has3D: catalog.hasCurated3D(for: ep)
            )
        }

        var upcomingEps: [PodcastEpisode] = []
        var seen = Set<String>()
        if let activeId = activeEpisode?.driveId {
            seen.insert(activeId)
        }
        for ep in manualQueue where seen.insert(ep.driveId).inserted {
            upcomingEps.append(ep)
            if upcomingEps.count >= 3 { break }
        }
        if upcomingEps.count < 3 {
            for ep in autoUpNextPreview(limit: 4) where seen.insert(ep.driveId).inserted {
                upcomingEps.append(ep)
                if upcomingEps.count >= 3 { break }
            }
        }
        let upNextSummaries = upcomingEps.map { ep in
            WidgetEpisodeSummary(
                driveId: ep.driveId,
                title: ep.splitTitle.headline,
                channelTitle: ep.channelTitle,
                primaryHub: ep.primaryHub,
                accentHex: ep.accentHex,
                durationSeconds: ep.durationSeconds,
                hasVideo: catalog.hasVideo(for: ep),
                has3D: catalog.hasCurated3D(for: ep)
            )
        }

        let isCurListened = activeEpisode.map { isListened($0.driveId) } ?? false
        let listenedCount = playCountCache.values.filter { $0 > 0 }.count
        let upNextKey = upNextSummaries.map(\.driveId).joined(separator: ",")
        let timeBucket = isPlaying ? Int(liveSec / 15.0) : Int(liveSec.rounded())
        let fingerprint = "\(activeSummary?.driveId ?? "none")|\(isPlaying)|\(isCurListened)|\(timeBucket)|\(Int(duration))|\(playbackRate)|\(upNextKey)|\(listenedCount)|\(catalog.episodes.count)"
        guard force || fingerprint != lastWidgetFingerprint else { return }
        lastWidgetFingerprint = fingerprint

        let snapshot = WidgetSnapshot(
            updatedAt: Date(),
            activeEpisode: activeSummary,
            isPlaying: isPlaying,
            currentTime: liveSec,
            duration: duration > 0 ? duration : (activeEpisode?.durationSeconds ?? 0),
            isCurrentListened: isCurListened,
            playbackRate: Double(playbackRate),
            upNext: upNextSummaries,
            listenedCount: listenedCount,
            totalEpisodesCount: catalog.episodes.count
        )
        WidgetSharedStore.save(snapshot, reloadTimelines: true)
    }

    private func loadLockScreenArtwork(for episode: PodcastEpisode) {
        let localKey = "local:\(episode.primaryHub)"
        if let localImg = UIImage(named: "hub-cover-\(episode.primaryHub)") {
            if cachedArtworkURLString == localKey, cachedArtworkImage != nil { return }
            artworkTask?.cancel()
            cachedArtworkURLString = localKey
            cachedArtworkImage = MPMediaItemArtwork(boundsSize: localImg.size) { _ in localImg }
            updateNowPlayingInfo()
            return
        }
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

    // MARK: - Sleep Timer (Battery-Safe One-Shot + Gentle 5s Volume Fade-Out)

    func extendSleepTimer(byMinutes minutes: Int = 5) {
        let extra = TimeInterval(max(1, minutes) * 60)
        cancelSleepFadeAndRestoreVolume()
        if sleepTimer == .off || sleepTimer == .endOfEpisode {
            sleepTimer = .m5
            return
        }
        if let target = sleepTargetDate {
            let newRem = max(0, target.timeIntervalSinceNow) + extra
            scheduleSleepRemaining(newRem)
        } else if let pausedRem = pausedSleepRemainingSeconds {
            let newRem = pausedRem + extra
            pausedSleepRemainingSeconds = newRem
            sleepRemainingSeconds = Int(newRem.rounded(.up))
        } else {
            scheduleSleepRemaining(extra)
        }
    }

    private func configureSleepTimer() {
        detachSleepDisplayTimer()
        sleepFireWorkItem?.cancel()
        sleepFireWorkItem = nil
        cancelSleepFadeAndRestoreVolume()
        sleepTargetDate = nil
        pausedSleepRemainingSeconds = nil
        updateActionAtItemEnd()

        if let mins = sleepTimer.minutes {
            scheduleSleepRemaining(TimeInterval(mins * 60))
        } else {
            sleepRemainingSeconds = nil
            syncQueuedUpNextItem()
        }
    }

    private func scheduleSleepRemaining(_ seconds: TimeInterval) {
        detachSleepDisplayTimer()
        sleepFireWorkItem?.cancel()
        sleepFireWorkItem = nil
        let clamped = max(1, seconds)
        sleepRemainingSeconds = Int(clamped.rounded(.up))

        if !isPlaying {
            sleepTargetDate = nil
            pausedSleepRemainingSeconds = clamped
            return
        }

        pausedSleepRemainingSeconds = nil
        let target = Date().addingTimeInterval(clamped)
        sleepTargetDate = target

        let fadeLead: TimeInterval = min(5.0, max(0.0, clamped - 0.5))
        let delayUntilFade = max(0.0, clamped - fadeLead)
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.beginSleepFadeOut(duration: fadeLead)
            }
        }
        sleepFireWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delayUntilFade, execute: work)

        refreshSleepDisplayTimer()
    }

    private func pauseSleepTimerIfRunning() {
        guard let target = sleepTargetDate else { return }
        let rem = max(1, target.timeIntervalSinceNow)
        sleepTargetDate = nil
        pausedSleepRemainingSeconds = rem
        sleepRemainingSeconds = Int(rem.rounded(.up))
        sleepFireWorkItem?.cancel()
        sleepFireWorkItem = nil
        detachSleepDisplayTimer()
    }

    private func resumeSleepTimerIfPaused() {
        guard sleepTimer.minutes != nil, let rem = pausedSleepRemainingSeconds else { return }
        scheduleSleepRemaining(rem)
    }

    private func beginSleepFadeOut(duration fadeDuration: TimeInterval) {
        guard sleepTimer.minutes != nil, isPlaying else { return }
        sleepFadeTask?.cancel()
        sleepFadeTask = Task { [weak self] in
            let steps = 15
            if fadeDuration > 0.2 {
                let stepNs = UInt64((fadeDuration / Double(steps)) * 1_000_000_000)
                for i in 1...steps {
                    try? await Task.sleep(nanoseconds: stepNs)
                    guard !Task.isCancelled else { return }
                    let vol = max(0.0, 1.0 - Float(i) / Float(steps))
                    await MainActor.run {
                        self?.queuePlayer.volume = vol
                    }
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.sleepTimer.minutes != nil else { return }
                self.sleepTimer = .off
                self.pause(byUser: true)
                self.queuePlayer.volume = 1.0
            }
        }
    }

    private func cancelSleepFadeAndRestoreVolume() {
        sleepFadeTask?.cancel()
        sleepFadeTask = nil
        if queuePlayer.volume != 1.0 {
            queuePlayer.volume = 1.0
        }
    }

    private func detachSleepDisplayTimer() {
        sleepCountdownTimer?.invalidate()
        sleepCountdownTimer = nil
    }

    private func refreshSleepDisplayTimer() {
        detachSleepDisplayTimer()
        guard isAppInForeground, let target = sleepTargetDate else { return }
        let rem = Int(max(0, target.timeIntervalSinceNow).rounded(.up))
        sleepRemainingSeconds = rem
        sleepCountdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isAppInForeground, let tgt = self.sleepTargetDate else {
                    self?.detachSleepDisplayTimer()
                    return
                }
                let remaining = Int(max(0, tgt.timeIntervalSinceNow).rounded(.up))
                self.sleepRemainingSeconds = remaining
                if remaining <= 0 {
                    self.detachSleepDisplayTimer()
                }
            }
        }
    }
}
