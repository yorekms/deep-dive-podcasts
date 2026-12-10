import Foundation
import UIKit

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

    private let fm = FileManager.default
    private let offlineDir: URL
    private let prebufferDir: URL
    private let transcriptDir: URL
    private let indexFileURL: URL
    private let downloadSession: URLSession
    private var prebufferOrder: [String] = []
    private var inFlightTasks: [String: Task<URL?, Never>] = [:]
    private let maxPrebufferedFiles = 4

    private init() {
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

    // MARK: - Permanent Offline Download

    func toggleOfflineDownload(for episode: PodcastEpisode) async {
        if isSavedOffline(episode.driveId) {
            removeOfflineDownload(driveId: episode.driveId)
        } else {
            await downloadPermanently(episode: episode)
        }
    }

    func downloadPermanently(episode: PodcastEpisode) async {
        let driveId = episode.driveId
        guard activeDownloads[driveId] == nil else { return }
        guard let remoteURL = episode.primaryRemoteStreamURL else { return }

        activeDownloads[driveId] = 0.02
        defer { activeDownloads.removeValue(forKey: driveId) }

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

        let bgTaskId = beginBackgroundDownloadTask(name: "ResonanceOfflineDownload")
        defer { endBackgroundDownloadTask(bgTaskId) }

        do {
            let (tempURL, response) = try await downloadSession.download(from: remoteURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let attrs = try fm.attributesOfItem(atPath: tempURL.path)
            let size = (attrs[.size] as? Int64) ?? 0
            guard size > 4096 else { return }

            try? fm.removeItem(at: dest)
            try fm.moveItem(at: tempURL, to: dest)
            markAccessibleWhileLocked(dest)
            registerSaved(episode: episode, sizeBytes: size)
            await cacheTranscriptIfAvailable(driveId: driveId)
        } catch {
            print("[OfflineStore] Permanent download failed for \(driveId): \(error)")
        }
    }

    func removeOfflineDownload(driveId: String) {
        try? fm.removeItem(at: offlineAudioURL(for: driveId))
        try? fm.removeItem(at: transcriptFileURL(for: driveId))
        savedEpisodes.removeValue(forKey: driveId)
        saveIndex()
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
