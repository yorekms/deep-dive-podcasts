import Foundation
import UIKit

// MARK: - Live Download Progress Delegate Bridge

private final class DownloadProgressBridge: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private struct Job {
        let driveId: String
        let destinationURL: URL
        let onProgress: @Sendable (Double) -> Void
        var lastReportTime: TimeInterval
        var lastReportedProgress: Double
        var continuation: CheckedContinuation<(URL, Int64)?, Never>?
    }

    private let lock = NSLock()
    private var jobsByTaskId: [Int: Job] = [:]
    private var tasksByDriveId: [String: URLSessionDownloadTask] = [:]

    func download(
        using session: URLSession,
        from remoteURL: URL,
        to destinationURL: URL,
        driveId: String,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> (URL, Int64)? {
        await withCheckedContinuation { continuation in
            let task = session.downloadTask(with: remoteURL)
            let taskId = task.taskIdentifier
            lock.lock()
            jobsByTaskId[taskId] = Job(
                driveId: driveId,
                destinationURL: destinationURL,
                onProgress: onProgress,
                lastReportTime: 0,
                lastReportedProgress: 0,
                continuation: continuation
            )
            tasksByDriveId[driveId] = task
            lock.unlock()
            task.resume()
        }
    }

    func cancel(driveId: String) {
        lock.lock()
        let task = tasksByDriveId.removeValue(forKey: driveId)
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = Date().timeIntervalSinceReferenceDate
        let fraction: Double
        if totalBytesExpectedToWrite > 0 {
            fraction = min(0.99, max(0.01, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        } else {
            fraction = min(0.92, max(0.02, Double(totalBytesWritten) / 45_000_000.0))
        }

        lock.lock()
        guard var job = jobsByTaskId[downloadTask.taskIdentifier] else {
            lock.unlock()
            return
        }
        let shouldReport = (now - job.lastReportTime >= 0.2) || (fraction - job.lastReportedProgress >= 0.02)
        if shouldReport {
            job.lastReportTime = now
            job.lastReportedProgress = fraction
            jobsByTaskId[downloadTask.taskIdentifier] = job
            let cb = job.onProgress
            lock.unlock()
            cb(fraction)
        } else {
            lock.unlock()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let httpOk = (downloadTask.response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? true

        lock.lock()
        guard var job = jobsByTaskId[downloadTask.taskIdentifier] else {
            lock.unlock()
            return
        }
        let dest = job.destinationURL
        let driveId = job.driveId
        let cont = job.continuation
        job.continuation = nil
        jobsByTaskId.removeValue(forKey: downloadTask.taskIdentifier)
        if tasksByDriveId[driveId]?.taskIdentifier == downloadTask.taskIdentifier {
            tasksByDriveId.removeValue(forKey: driveId)
        }
        lock.unlock()

        guard httpOk else {
            cont?.resume(returning: nil)
            return
        }

        let fm = FileManager.default
        do {
            let attrs = try fm.attributesOfItem(atPath: location.path)
            let size = (attrs[.size] as? Int64) ?? 0
            guard size > 4096 else {
                cont?.resume(returning: nil)
                return
            }
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: location, to: dest)
            try? fm.setAttributes([.protectionKey: FileProtectionType.none], ofItemAtPath: dest.path)
            cont?.resume(returning: (dest, size))
        } catch {
            cont?.resume(returning: nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard var job = jobsByTaskId.removeValue(forKey: task.taskIdentifier) else {
            lock.unlock()
            return
        }
        if tasksByDriveId[job.driveId]?.taskIdentifier == task.taskIdentifier {
            tasksByDriveId.removeValue(forKey: job.driveId)
        }
        let cont = job.continuation
        job.continuation = nil
        lock.unlock()

        cont?.resume(returning: nil)
    }
}

// MARK: - Offline Store

@MainActor
final class OfflineStore: ObservableObject {
    static let shared = OfflineStore()

    struct SavedEntry: Codable, Hashable, Identifiable {
        var id: String { driveId }
        let driveId: String
        let title: String
        let hub: String
        let sizeBytes: Int64
        let savedAt: Date
    }

    @Published private(set) var savedEpisodes: [String: SavedEntry] = [:]
    @Published private(set) var activeDownloads: [String: Double] = [:]
    @Published private(set) var prebufferedDriveIds: Set<String> = []
    @Published var lastDownloadNotice: String?

    @Published var wifiOnlyDownloads: Bool {
        didSet {
            UserDefaults.standard.set(wifiOnlyDownloads, forKey: "resonance_wifi_only_dl_v1")
        }
    }

    private let fm = FileManager.default
    private let offlineDir: URL
    private let prebufferDir: URL
    private let transcriptDir: URL
    private let indexFileURL: URL
    private let downloadSession: URLSession
    private let trackedSession: URLSession
    private let progressBridge = DownloadProgressBridge()
    private var prebufferOrder: [String] = []
    private var inFlightTasks: [String: Task<URL?, Never>] = [:]
    private let maxPrebufferedFiles = 4

    private init() {
        self.wifiOnlyDownloads = UserDefaults.standard.bool(forKey: "resonance_wifi_only_dl_v1")

        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!

        self.offlineDir = appSupport.appendingPathComponent("ResonanceOfflineAudio", isDirectory: true)
        self.transcriptDir = appSupport.appendingPathComponent("ResonanceOfflineTranscripts", isDirectory: true)
        self.prebufferDir = caches.appendingPathComponent("ResonanceNextBuffer", isDirectory: true)
        self.indexFileURL = appSupport.appendingPathComponent("ResonanceOfflineAudio/index.json")

        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = true
        cfg.allowsCellularAccess = true
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 600
        self.downloadSession = URLSession(configuration: cfg)

        let trackedCfg = URLSessionConfiguration.default
        trackedCfg.waitsForConnectivity = true
        trackedCfg.allowsCellularAccess = true
        trackedCfg.timeoutIntervalForRequest = 45
        trackedCfg.timeoutIntervalForResource = 600
        self.trackedSession = URLSession(configuration: trackedCfg, delegate: progressBridge, delegateQueue: nil)

        try? fm.createDirectory(at: offlineDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: transcriptDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: prebufferDir, withIntermediateDirectories: true)

        // Ensure offline and pre-buffered audio stay readable by AVQueuePlayer while the iPhone screen is locked.
        markAccessibleWhileLocked(offlineDir)
        markAccessibleWhileLocked(prebufferDir)
        markAccessibleWhileLocked(transcriptDir)

        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        var mutableOfflineDir = offlineDir
        try? mutableOfflineDir.setResourceValues(rv)

        loadIndex()
        scanPrebufferDirectory()
    }

    var totalOfflineBytes: Int64 {
        savedEpisodes.values.reduce(0) { $0 + $1.sizeBytes }
    }

    var formattedTotalSize: String {
        Self.formatBytes(totalOfflineBytes)
    }

    var prebufferTotalBytes: Int64 {
        guard let files = try? fm.contentsOfDirectory(at: prebufferDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(0) { sum, url in
            guard url.pathExtension.lowercased() == "m4a" else { return sum }
            let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(sz)
        }
    }

    var formattedPrebufferSize: String {
        Self.formatBytes(prebufferTotalBytes)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0.0 MB" }
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 1024 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }

    func isSavedOffline(_ driveId: String) -> Bool {
        guard savedEpisodes[driveId] != nil else { return false }
        return fm.fileExists(atPath: offlineAudioURL(for: driveId).path)
    }

    /// Returns a local `file://` URL if the episode is either permanently downloaded OR pre-buffered on disk for gapless Auto-Next.
    func playableLocalFileURL(for driveId: String) -> URL? {
        let perm = offlineAudioURL(for: driveId)
        if fm.fileExists(atPath: perm.path), (try? fm.attributesOfItem(atPath: perm.path)[.size] as? Int64 ?? 0) ?? 0 > 4096 {
            return perm
        }
        let pre = prebufferAudioURL(for: driveId)
        if fm.fileExists(atPath: pre.path), (try? fm.attributesOfItem(atPath: pre.path)[.size] as? Int64 ?? 0) ?? 0 > 4096 {
            return pre
        }
        return nil
    }

    func offlineAudioURL(for driveId: String) -> URL {
        let safe = sanitizeFilename(driveId)
        return offlineDir.appendingPathComponent("\(safe).m4a")
    }

    func prebufferAudioURL(for driveId: String) -> URL {
        let safe = sanitizeFilename(driveId)
        return prebufferDir.appendingPathComponent("\(safe).m4a")
    }

    /// Generates (once) a 44.1 kHz stereo 16-bit PCM silent WAV file for lock-screen-safe inter-episode pauses inside `AVQueuePlayer`.
    func interEpisodeSilenceURL(durationSeconds: Double = 2.0) -> URL? {
        let tenths = max(5, Int((durationSeconds * 10.0).rounded()))
        let dest = prebufferDir.appendingPathComponent("resonance_silence_\(tenths)ds_44k.wav")
        if fm.fileExists(atPath: dest.path),
           let sz = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? Int64), sz > 4096 {
            markAccessibleWhileLocked(dest)
            return dest
        }

        let sampleRate: UInt32 = 44_100
        let channels: UInt16 = 2
        let bitsPerSample: UInt16 = 16
        let blockAlign: UInt16 = channels * (bitsPerSample / 8)
        let byteRate: UInt32 = sampleRate * UInt32(blockAlign)
        let frameCount = UInt32(Double(sampleRate) * durationSeconds)
        let dataSize: UInt32 = frameCount * UInt32(blockAlign)
        let riffSize: UInt32 = 36 + dataSize

        var wav = Data(capacity: Int(44 + dataSize))
        func appendLE<T: FixedWidthInteger>(_ val: T) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }
        wav.append(contentsOf: "RIFF".utf8)
        appendLE(riffSize)
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // Linear PCM
        appendLE(channels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        wav.append(contentsOf: "data".utf8)
        appendLE(dataSize)
        wav.append(Data(count: Int(dataSize)))

        do {
            try wav.write(to: dest, options: .atomic)
            markAccessibleWhileLocked(dest)
            return dest
        } catch {
            return nil
        }
    }

    // MARK: - Permanent Offline Download (With Live Percentage Progress & Cancel)

    func toggleOfflineDownload(for episode: PodcastEpisode) async {
        if activeDownloads[episode.driveId] != nil {
            cancelDownload(driveId: episode.driveId)
        } else if isSavedOffline(episode.driveId) {
            removeOfflineDownload(driveId: episode.driveId)
        } else {
            await downloadPermanently(episode: episode)
        }
    }

    func cancelDownload(driveId: String) {
        progressBridge.cancel(driveId: driveId)
        activeDownloads.removeValue(forKey: driveId)
    }

    func downloadPermanently(episode: PodcastEpisode) async {
        let driveId = episode.driveId
        guard activeDownloads[driveId] == nil else { return }
        guard let remoteURL = episode.primaryRemoteStreamURL else { return }

        lastDownloadNotice = nil

        let dest = offlineAudioURL(for: driveId)
        let pre = prebufferAudioURL(for: driveId)
        if fm.fileExists(atPath: pre.path),
           let sz = (try? fm.attributesOfItem(atPath: pre.path)[.size] as? Int64), sz > 4096 {
            try? fm.removeItem(at: dest)
            if (try? fm.moveItem(at: pre, to: dest)) != nil {
                markAccessibleWhileLocked(dest)
                prebufferedDriveIds.remove(driveId)
                registerSaved(episode: episode, sizeBytes: sz)
                await cacheTranscriptIfAvailable(driveId: driveId)
                return
            }
        }

        if wifiOnlyDownloads && AudioPlayerEngine.shared.isCellularOrConstrained {
            lastDownloadNotice = "Wi-Fi Only Downloads is enabled — connect to Wi-Fi or turn it off in Settings."
            return
        }

        activeDownloads[driveId] = 0.01
        defer { activeDownloads.removeValue(forKey: driveId) }

        let bgTaskId = beginBackgroundDownloadTask(name: "ResonanceOfflineDownload")
        defer { endBackgroundDownloadTask(bgTaskId) }

        let result = await progressBridge.download(
            using: trackedSession,
            from: remoteURL,
            to: dest,
            driveId: driveId,
            onProgress: { [weak self] pct in
                Task { @MainActor in
                    guard let self, self.activeDownloads[driveId] != nil else { return }
                    self.activeDownloads[driveId] = pct
                }
            }
        )

        if let (_, size) = result {
            markAccessibleWhileLocked(dest)
            registerSaved(episode: episode, sizeBytes: size)
            await cacheTranscriptIfAvailable(driveId: driveId)
        }
    }

    func removeOfflineDownload(driveId: String) {
        try? fm.removeItem(at: offlineAudioURL(for: driveId))
        try? fm.removeItem(at: transcriptFileURL(for: driveId))
        savedEpisodes.removeValue(forKey: driveId)
        saveIndex()
    }

    @discardableResult
    func removePlayedDownloads(isListened: (String) -> Bool, excluding activeDriveId: String? = nil) -> Int {
        let targets = savedEpisodes.keys.filter { id in
            id != activeDriveId && isListened(id)
        }
        for id in targets {
            removeOfflineDownload(driveId: id)
        }
        return targets.count
    }

    func removeAllDownloads(excluding activeDriveId: String? = nil) {
        let targets = Array(savedEpisodes.keys).filter { $0 != activeDriveId }
        for id in targets {
            removeOfflineDownload(driveId: id)
        }
    }

    func clearPrebufferCache(excluding activeDriveId: String? = nil) {
        guard let files = try? fm.contentsOfDirectory(at: prebufferDir, includingPropertiesForKeys: nil) else { return }
        let protectedName = activeDriveId.map { sanitizeFilename($0) }
        for f in files where f.pathExtension.lowercased() == "m4a" {
            let id = f.deletingPathExtension().lastPathComponent
            if id == protectedName { continue }
            try? fm.removeItem(at: f)
            prebufferedDriveIds.remove(id)
            prebufferOrder.removeAll { $0 == id }
        }
    }

    // MARK: - Rolling Disk Pre-Buffer for 0-Second Lock-Screen Auto-Next

    /// Pre-downloads the next episode onto native flash storage (`file://` URL) so `AVQueuePlayer` transitions in 0.00s even with screen locked or in dead zones.
    func prebufferForUpNext(_ episode: PodcastEpisode, protectedDriveId: String? = nil) async -> URL? {
        let driveId = episode.driveId
        if let existing = playableLocalFileURL(for: driveId) {
            prebufferedDriveIds.insert(driveId)
            return existing
        }
        if let existingTask = inFlightTasks[driveId] {
            return await existingTask.value
        }
        guard let remoteURL = episode.primaryRemoteStreamURL else { return nil }

        let dest = prebufferAudioURL(for: driveId)
        let session = downloadSession
        let bgTaskId = beginBackgroundDownloadTask(name: "ResonancePrebuffer")

        let task = Task<URL?, Never> { [weak self] in
            defer {
                Task { @MainActor in
                    self?.endBackgroundDownloadTask(bgTaskId)
                }
            }
            do {
                let (tempURL, resp) = try await session.download(from: remoteURL)
                guard !Task.isCancelled,
                      let http = resp as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else { return nil }
                let size = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? Int64) ?? 0
                guard size > 4096 else { return nil }
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tempURL, to: dest)
                try? FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.none],
                    ofItemAtPath: dest.path
                )
                await MainActor.run {
                    self?.recordPrebuffered(driveId: driveId, protectedDriveId: protectedDriveId)
                }
                return dest
            } catch {
                return nil
            }
        }
        inFlightTasks[driveId] = task
        let result = await task.value
        inFlightTasks.removeValue(forKey: driveId)
        return result
    }

    // MARK: - Transcript Cache

    func cachedTranscript(for driveId: String) -> TranscriptDocument? {
        let url = transcriptFileURL(for: driveId)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(TranscriptDocument.self, from: data)
    }

    func saveTranscript(_ doc: TranscriptDocument, for driveId: String) {
        let url = transcriptFileURL(for: driveId)
        if let data = try? JSONEncoder().encode(doc) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func cacheTranscriptIfAvailable(driveId: String) async {
        guard let encoded = driveId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/transcripts/\(encoded).json") else { return }
        if let (data, resp) = try? await downloadSession.data(from: url),
           let http = resp as? HTTPURLResponse, http.statusCode == 200,
           let doc = try? JSONDecoder().decode(TranscriptDocument.self, from: data) {
            saveTranscript(doc, for: driveId)
        }
    }

    private func transcriptFileURL(for driveId: String) -> URL {
        transcriptDir.appendingPathComponent("\(sanitizeFilename(driveId)).json")
    }

    // MARK: - Persistence & Lock-Screen Protection Helpers

    private func markAccessibleWhileLocked(_ url: URL) {
        try? fm.setAttributes(
            [.protectionKey: FileProtectionType.none],
            ofItemAtPath: url.path
        )
    }

    private final class BackgroundTaskToken: @unchecked Sendable {
        var id: UIBackgroundTaskIdentifier = .invalid
    }

    private func beginBackgroundDownloadTask(name: String) -> UIBackgroundTaskIdentifier {
        let token = BackgroundTaskToken()
        token.id = UIApplication.shared.beginBackgroundTask(withName: name) {
            if token.id != .invalid {
                UIApplication.shared.endBackgroundTask(token.id)
                token.id = .invalid
            }
        }
        return token.id
    }

    private func endBackgroundDownloadTask(_ taskId: UIBackgroundTaskIdentifier) {
        guard taskId != .invalid else { return }
        UIApplication.shared.endBackgroundTask(taskId)
    }

    private func registerSaved(episode: PodcastEpisode, sizeBytes: Int64) {
        savedEpisodes[episode.driveId] = SavedEntry(
            driveId: episode.driveId,
            title: episode.splitTitle.headline,
            hub: episode.channelTitle,
            sizeBytes: sizeBytes,
            savedAt: Date()
        )
        saveIndex()
    }

    private func recordPrebuffered(driveId: String, protectedDriveId: String? = nil) {
        prebufferedDriveIds.insert(driveId)
        prebufferOrder.removeAll { $0 == driveId }
        prebufferOrder.append(driveId)
        while prebufferOrder.count > maxPrebufferedFiles {
            guard let evictIdx = prebufferOrder.firstIndex(where: { $0 != driveId && $0 != protectedDriveId }) else {
                break
            }
            let evicted = prebufferOrder.remove(at: evictIdx)
            prebufferedDriveIds.remove(evicted)
            if !isSavedOffline(evicted) {
                try? fm.removeItem(at: prebufferAudioURL(for: evicted))
            }
        }
    }

    private func scanPrebufferDirectory() {
        guard let files = try? fm.contentsOfDirectory(at: prebufferDir, includingPropertiesForKeys: [.fileSizeKey]) else { return }
        for f in files where f.pathExtension.lowercased() == "m4a" {
            markAccessibleWhileLocked(f)
            let id = f.deletingPathExtension().lastPathComponent
            prebufferedDriveIds.insert(id)
            prebufferOrder.append(id)
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexFileURL),
              let decoded = try? JSONDecoder().decode([String: SavedEntry].self, from: data) else { return }
        self.savedEpisodes = decoded.filter {
            let url = offlineAudioURL(for: $0.key)
            guard fm.fileExists(atPath: url.path) else { return false }
            markAccessibleWhileLocked(url)
            return true
        }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(savedEpisodes) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }

    private func sanitizeFilename(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
    }
}
