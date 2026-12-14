import Foundation

// MARK: - Non-Isolated Wire JSON DTOs (Sendable across TaskGroup workers)

private struct RawNetworkJSON: Decodable, Sendable {
    struct SiteItem: Decodable, Sendable {
        let slug: String
        let label: String?
        let url: String?
    }
    let sites: [SiteItem]?
}

private struct RawHubJSON: Decodable, Sendable {
    struct RawSection: Decodable, Sendable {
        let pill: String?
        let heading: String?
        let episodes: [RawEpisode]?
    }
    struct RawEpisode: Decodable, Sendable {
        let ep: Int?
        let id: String
        let label: String?
        let gh: String?
        let tag: String?
        let notes: String?
        let kind: String?
        let homeHub: String?
        let pairedWith: String?
        let pairedTitle: String?
        let sources: [EpisodeSource]?
        let pdbs: [PdbStructure]?
        let trial: TrialDossier?
        let audioPending: Bool?

        enum CodingKeys: String, CodingKey {
            case ep, id, label, gh, tag, notes, kind, homeHub, pairedWith, pairedTitle, sources, pdbs, trial
            case audioPending = "audio_pending"
        }
    }

    let slug: String?
    let url: String?
    let title: String?
    let subtitle: String?
    let accent: String?
    let rss: String?
    let cover: String?
    let sections: [RawSection]?
}

private struct RawWorkedCalculationsJSON: Decodable, Sendable {
    let episodes: [String: [WorkedCalculation]]?
}

private struct RawCinemaJSON: Decodable, Sendable {
    let heroes: [MolecularCinemaHero]?
}

private struct RawTmMembranesJSON: Decodable, Sendable {
    struct PlaneStub: Decodable, Sendable {
        let src: String?
    }
    let planes: [String: PlaneStub]?
}

@MainActor
final class CatalogService: ObservableObject {
    static let shared = CatalogService()

    static let baseURL = "https://yorekms.github.io/deep-dive-podcasts"
    static let defaultHubSlugs: [String] = [
        "scientific-theories",
        "biophysics",
        "consciousness",
        "pharmacology",
        "oncology",
        "medical-testing",
        "cell-death",
        "forensic-medicine",
        "nutrition-metabolism",
        "ancient-medicine",
        "philosophy-science",
        "human-origins",
        "religion-cooperation",
        "characters",
        "clinical-trials"
    ]
    private static let nonPodcastSlugs: Set<String> = [
        "scientist", "study-apps", "scientific-software", "clampflow", "statweave"
    ]

    @Published private(set) var channels: [SubjectChannel] = []
    @Published private(set) var episodes: [PodcastEpisode] = []
    @Published private(set) var populatedSeries: [(EpisodeSeries, Int)] = []
    @Published private(set) var workedCalculationsByDriveId: [String: [WorkedCalculation]] = [:]
    @Published private(set) var cinemaHeroes: [MolecularCinemaHero] = []
    @Published private(set) var tmMembranePdbs: Set<String> = []
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var lastSyncError: String?

    private var episodeSeriesLookup: [String: Set<EpisodeSeries>] = [:]
    private var cinemaByDriveId: [String: [MolecularCinemaHero]] = [:]
    private var cinemaByEp: [Int: [MolecularCinemaHero]] = [:]
    private var cinemaByPdb: [String: [MolecularCinemaHero]] = [:]
    private var lastSavedAt: Date?
    private let cacheFileURL: URL
    private let workedCalcCacheURL: URL
    private let cinemaCacheURL: URL
    private let tmMembranesCacheURL: URL

    /// True if cached catalog snapshot is less than 6 hours old (avoids re-downloading 23 MB on every launch; manual ↻ always refreshes!).
    var isCacheFresh: Bool {
        guard !episodes.isEmpty, let saved = lastSavedAt else { return false }
        return Date().timeIntervalSince(saved) < 6 * 3600
    }

    func workedCalculations(for driveId: String) -> [WorkedCalculation] {
        workedCalculationsByDriveId[driveId] ?? []
    }

    func cinemaHeroes(for ep: PodcastEpisode) -> [MolecularCinemaHero] {
        var seen = Set<String>()
        var result: [MolecularCinemaHero] = []
        if let list = cinemaByDriveId[ep.driveId] {
            for h in list where seen.insert(h.slug).inserted {
                result.append(h)
            }
        }
        if let epNum = ep.epNumber, let list = cinemaByEp[epNum] {
            for h in list where seen.insert(h.slug).inserted {
                result.append(h)
            }
        }
        return result.sorted { ($0.isShowcase ? 1 : 0) > ($1.isShowcase ? 1 : 0) }
    }

    func relatedCinemaHeroes(for ep: PodcastEpisode) -> [MolecularCinemaHero] {
        guard cinemaHeroes(for: ep).isEmpty, !ep.pdbs.isEmpty else { return [] }
        var seen = Set<String>()
        var result: [MolecularCinemaHero] = []
        for p in ep.pdbs {
            let pid = p.id.uppercased()
            if let matches = cinemaByPdb[pid] {
                for h in matches where seen.insert(h.slug).inserted {
                    result.append(h)
                    if result.count >= 2 { return result }
                }
            }
        }
        return result
    }

    func mechanismRig(for ep: PodcastEpisode) -> MechanismLabRig? {
        MechanismLabRig.rig(forEpisode: ep.epNumber)
    }

    func hasBilayer(pdbId: String) -> Bool {
        tmMembranePdbs.contains(pdbId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
    }

    func hasCurated3D(for ep: PodcastEpisode) -> Bool {
        if mechanismRig(for: ep) != nil { return true }
        if !(cinemaByDriveId[ep.driveId]?.isEmpty ?? true) { return true }
        if let epNum = ep.epNumber, !(cinemaByEp[epNum]?.isEmpty ?? true) { return true }
        return false
    }

    func defaultMolecularTarget(for ep: PodcastEpisode) -> MolecularViewerTarget {
        if let mech = mechanismRig(for: ep) {
            return MolecularViewerTarget(kind: .mechanism(mech), driveId: ep.driveId, epNumber: ep.epNumber)
        }
        if let topHero = cinemaHeroes(for: ep).first {
            return MolecularViewerTarget(
                kind: .hero(slug: topHero.slug, label: topHero.shortLabel, isShowcase: topHero.isShowcase),
                driveId: ep.driveId,
                epNumber: ep.epNumber
            )
        }
        if let firstPdb = ep.pdbs.first, !firstPdb.id.isEmpty {
            return MolecularViewerTarget(
                kind: .pdb(id: firstPdb.id, allPdbs: ep.pdbs.map(\.id), title: ep.splitTitle.headline),
                driveId: ep.driveId,
                epNumber: ep.epNumber
            )
        }
        return MolecularViewerTarget(kind: .cinemaLibrary, driveId: ep.driveId, epNumber: ep.epNumber)
    }

    private func rebuildCinemaIndex(for heroes: [MolecularCinemaHero]) {
        var byDrive: [String: [MolecularCinemaHero]] = [:]
        var byEp: [Int: [MolecularCinemaHero]] = [:]
        var byPdb: [String: [MolecularCinemaHero]] = [:]
        for h in heroes where !h.slug.isEmpty {
            if !h.driveId.isEmpty {
                byDrive[h.driveId, default: []].append(h)
            }
            if h.ep > 0 {
                byEp[h.ep, default: []].append(h)
            }
            for pid in h.pdbs where pid.count == 4 {
                byPdb[pid, default: []].append(h)
            }
        }
        for k in byDrive.keys { byDrive[k]?.sort { ($0.isShowcase ? 1 : 0) > ($1.isShowcase ? 1 : 0) } }
        for k in byEp.keys { byEp[k]?.sort { ($0.isShowcase ? 1 : 0) > ($1.isShowcase ? 1 : 0) } }
        for k in byPdb.keys { byPdb[k]?.sort { ($0.isShowcase ? 1 : 0) > ($1.isShowcase ? 1 : 0) } }
        self.cinemaByDriveId = byDrive
        self.cinemaByEp = byEp
        self.cinemaByPdb = byPdb
    }

    func episodeMatchesSeries(_ driveId: String, _ series: EpisodeSeries) -> Bool {
        episodeSeriesLookup[driveId]?.contains(series) ?? false
    }

    private func rebuildSeriesIndex(for list: [PodcastEpisode]) {
        var lookup: [String: Set<EpisodeSeries>] = [:]
        var counts: [EpisodeSeries: Int] = [:]
        lookup.reserveCapacity(list.count)
        for ep in list {
            var matched = Set<EpisodeSeries>()
            for s in EpisodeSeries.allCases where s.matches(ep) {
                matched.insert(s)
                counts[s, default: 0] += 1
            }
            if !matched.isEmpty {
                lookup[ep.driveId] = matched
            }
        }
        self.episodeSeriesLookup = lookup
        self.populatedSeries = EpisodeSeries.allCases.compactMap { s in
            let c = counts[s] ?? 0
            return c > 0 ? (s, c) : nil
        }
    }

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("ResonanceCatalog", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.cacheFileURL = dir.appendingPathComponent("catalog_snapshot_v2.json")
        self.workedCalcCacheURL = dir.appendingPathComponent("worked_calculations_v1.json")
        self.cinemaCacheURL = dir.appendingPathComponent("cinema_heroes_v1.json")
        self.tmMembranesCacheURL = dir.appendingPathComponent("tm_membranes_v1.json")
        // Clean up legacy v1 cache if present so upgraded installs immediately populate forensic_warts
        let legacyV1 = dir.appendingPathComponent("catalog_snapshot_v1.json")
        if !FileManager.default.fileExists(atPath: cacheFileURL.path),
           FileManager.default.fileExists(atPath: legacyV1.path) {
            try? FileManager.default.removeItem(at: legacyV1)
        }
        loadCachedSnapshot()
        loadCachedWorkedCalculations()
        loadCachedCinemaData()
    }

    // MARK: - Sync All 15 Subject Hubs

    func refreshCatalog() async {
        guard !isSyncing else { return }
        isSyncing = true
        lastSyncError = nil
        defer { isSyncing = false }

        let bust = Int(Date().timeIntervalSince1970 / 300)
        var labelMap: [String: String] = [:]
        var discoveredSlugs = Self.defaultHubSlugs

        if let netURL = URL(string: "\(Self.baseURL)/hub/network.json?v=\(bust)"),
           let (netData, netResp) = try? await URLSession.shared.data(from: netURL),
           let http = netResp as? HTTPURLResponse, http.statusCode == 200,
           let net = try? JSONDecoder().decode(RawNetworkJSON.self, from: netData) {
            for site in net.sites ?? [] {
                if let lbl = site.label, !lbl.isEmpty {
                    labelMap[site.slug] = lbl
                }
                if !Self.nonPodcastSlugs.contains(site.slug) && !discoveredSlugs.contains(site.slug) {
                    discoveredSlugs.append(site.slug)
                }
            }
        }

        let base = Self.baseURL
        let fetchedHubs: [(Int, String, RawHubJSON)] = await withTaskGroup(of: (Int, String, RawHubJSON)?.self) { group in
            for (idx, slug) in discoveredSlugs.enumerated() {
                group.addTask {
                    guard let url = URL(string: "\(base)/hub/data/\(slug).json?v=\(bust)") else { return nil }
                    guard let (data, resp) = try? await URLSession.shared.data(from: url),
                          let http = resp as? HTTPURLResponse, http.statusCode == 200,
                          let hub = try? JSONDecoder().decode(RawHubJSON.self, from: data) else {
                        return nil
                    }
                    return (idx, slug, hub)
                }
            }
            var collected: [(Int, String, RawHubJSON)] = []
            for await item in group {
                if let item { collected.append(item) }
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        guard !fetchedHubs.isEmpty else {
            if episodes.isEmpty {
                lastSyncError = "Offline — connect once to sync the 15-hub Deep Dive catalog."
            }
            return
        }

        var builtChannels: [SubjectChannel] = []
        var episodeMap: [String: PodcastEpisode] = [:]
        var insertionOrder: [String] = []

        for (_, slug, hub) in fetchedHubs {
            var hubEpIds: [String] = []
            var seenInHub = Set<String>()
            var secCounts: [SectionCount] = []
            let hubTitle = hub.title ?? labelMap[slug] ?? slug.capitalized
            let hubLabel = labelMap[slug] ?? hubTitle
            let accent = hub.accent ?? "#06B6D4"

            for (secIdx, sec) in (hub.sections ?? []).enumerated() {
                let secName = (sec.pill ?? sec.heading ?? "Section \(secIdx + 1)").trimmingCharacters(in: .whitespacesAndNewlines)
                var validCount = 0

                for rawEp in sec.episodes ?? [] {
                    let driveId = rawEp.id.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !driveId.isEmpty else { continue }
                    // Skip atlas-only entries (clinical trials, scientific theories dossiers, audio-pending) that have no podcast audio yet
                    let hasGH = !(rawEp.gh?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                    if !hasGH && (slug == "clinical-trials" || driveId.hasPrefix("atlas-") || driveId.hasPrefix("trial-") || rawEp.audioPending == true) {
                        continue
                    }

                    validCount += 1
                    let orderVal = hubEpIds.count
                    if !seenInHub.contains(driveId) {
                        seenInHub.insert(driveId)
                        hubEpIds.append(driveId)
                    }

                    let parsedDur = Self.parseDurationSeconds(from: rawEp.tag)
                    if var existing = episodeMap[driveId] {
                        if !existing.hubs.contains(slug) { existing.hubs.append(slug) }
                        if !existing.hubTitles.contains(hubLabel) { existing.hubTitles.append(hubLabel) }
                        existing.hubSectionMap[slug] = secName
                        if existing.hubOrderMap[slug] == nil { existing.hubOrderMap[slug] = orderVal }
                        if existing.epNumber == nil, let epNum = rawEp.ep { existing.epNumber = epNum }
                        if existing.ghUrl == nil, let gh = rawEp.gh, !gh.isEmpty { existing.ghUrl = gh }
                        if existing.trial == nil, let tr = rawEp.trial { existing.trial = tr }
                        if existing.sources.isEmpty, let srcs = rawEp.sources, !srcs.isEmpty { existing.sources = srcs }
                        if existing.pdbs.isEmpty, let pdbs = rawEp.pdbs, !pdbs.isEmpty { existing.pdbs = pdbs }
                        if existing.kind == nil || existing.kind?.isEmpty == true, let k = rawEp.kind, !k.isEmpty { existing.kind = k }
                        if existing.pairedWith == nil, let pw = rawEp.pairedWith, !pw.isEmpty { existing.pairedWith = pw }
                        if existing.pairedTitle == nil, let pt = rawEp.pairedTitle, !pt.isEmpty { existing.pairedTitle = pt }
                        if rawEp.homeHub == slug {
                            existing.primaryHub = slug
                            existing.channelTitle = hubLabel
                            existing.coverUrl = hub.cover ?? existing.coverUrl
                            existing.accentHex = accent
                            if let k = rawEp.kind, !k.isEmpty { existing.kind = k }
                            if let t = rawEp.tag, !t.isEmpty { existing.rawTag = t }
                        } else if (existing.rawTag == nil || existing.rawTag?.lowercased().hasPrefix("deep dive") == true),
                                  let t = rawEp.tag, !t.isEmpty, !t.lowercased().hasPrefix("deep dive") {
                            existing.rawTag = t
                        }
                        episodeMap[driveId] = existing
                    } else {
                        let cleanLabel = (rawEp.label ?? "Deep Dive Episode")
                            .replacingOccurrences(of: #"\s*\b\d+\s*m\b\s*$"#, with: "", options: .regularExpression)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        let notesText = (rawEp.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let ep = PodcastEpisode(
                            driveId: driveId,
                            epNumber: rawEp.ep,
                            title: cleanLabel,
                            description: notesText.isEmpty ? hubLabel : notesText,
                            durationSeconds: parsedDur,
                            ghUrl: rawEp.gh,
                            fallbackStreamUrl: "https://drive.google.com/uc?export=download&id=\(driveId)",
                            coverUrl: hub.cover,
                            accentHex: accent,
                            primaryHub: rawEp.homeHub ?? slug,
                            channelTitle: hubLabel,
                            carrdUrl: hub.url,
                            kind: rawEp.kind,
                            rawTag: rawEp.tag,
                            pairedWith: rawEp.pairedWith,
                            pairedTitle: rawEp.pairedTitle,
                            hubs: [slug],
                            hubTitles: [hubLabel],
                            hubSectionMap: [slug: secName],
                            hubOrderMap: [slug: orderVal],
                            sources: rawEp.sources ?? [],
                            pdbs: rawEp.pdbs ?? [],
                            trial: rawEp.trial
                        )
                        episodeMap[driveId] = ep
                        insertionOrder.append(driveId)
                    }
                }

                if validCount > 0 {
                    secCounts.append(SectionCount(pill: secName, count: validCount))
                }
            }

            guard !hubEpIds.isEmpty else { continue }
            builtChannels.append(
                SubjectChannel(
                    slug: slug,
                    title: hubTitle,
                    label: hubLabel,
                    subtitle: hub.subtitle ?? "",
                    url: hub.url ?? "https://yorekms.github.io/deep-dive-podcasts/",
                    rss: hub.rss ?? "\(Self.baseURL)/feed.xml",
                    coverUrl: hub.cover ?? "\(Self.baseURL)/covers/cover-consciousness.png",
                    accent: accent,
                    episodeCount: hubEpIds.count,
                    episodeIds: hubEpIds,
                    sectionCounts: secCounts
                )
            )
        }

        let sortedEpisodes = insertionOrder
            .compactMap { episodeMap[$0] }
            .sorted { a, b in
                let na = a.epNumber ?? 0
                let nb = b.epNumber ?? 0
                if na != nb { return na > nb }
                return a.title < b.title
            }

        let now = Date()
        self.channels = builtChannels
        self.episodes = sortedEpisodes
        self.lastSavedAt = now
        rebuildSeriesIndex(for: sortedEpisodes)
        saveSnapshot(CatalogSnapshot(savedAt: now, channels: builtChannels, episodes: sortedEpisodes))
        async let wcTask: Void = refreshWorkedCalculations(bust: bust)
        async let cinemaTask: Void = refreshCinemaCatalog(bust: bust)
        _ = await (wcTask, cinemaTask)
    }

    func ensureWorkedCalculationsLoaded() async {
        guard workedCalculationsByDriveId.isEmpty else { return }
        let bust = Int(Date().timeIntervalSince1970 / 300)
        await refreshWorkedCalculations(bust: bust)
    }

    func ensureCinemaCatalogLoaded() async {
        guard cinemaHeroes.isEmpty || tmMembranePdbs.isEmpty else { return }
        let bust = Int(Date().timeIntervalSince1970 / 300)
        await refreshCinemaCatalog(bust: bust)
    }

    private func refreshCinemaCatalog(bust: Int) async {
        if let cinemaURL = URL(string: "\(Self.baseURL)/hub/cinema/cinema.json?v=\(bust)") {
            do {
                let (data, resp) = try await URLSession.shared.data(from: cinemaURL)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(RawCinemaJSON.self, from: data),
                   let list = decoded.heroes, !list.isEmpty {
                    self.cinemaHeroes = list
                    rebuildCinemaIndex(for: list)
                    if let encoded = try? JSONEncoder().encode(list) {
                        try? encoded.write(to: cinemaCacheURL, options: .atomic)
                    }
                }
            } catch {
                // Keep cached cinema heroes when offline
            }
        }
        if let tmURL = URL(string: "\(Self.baseURL)/hub/cinema/tm-membranes.json?v=\(bust)") {
            do {
                let (data, resp) = try await URLSession.shared.data(from: tmURL)
                if let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(RawTmMembranesJSON.self, from: data),
                   let planes = decoded.planes, !planes.isEmpty {
                    let ids = Set(planes.keys.map { $0.uppercased() })
                    self.tmMembranePdbs = ids
                    if let encoded = try? JSONEncoder().encode(Array(ids)) {
                        try? encoded.write(to: tmMembranesCacheURL, options: .atomic)
                    }
                }
            } catch {
                // Keep cached membrane PDBs when offline
            }
        }
    }

    private func loadCachedCinemaData() {
        if let data = try? Data(contentsOf: cinemaCacheURL),
           let decoded = try? JSONDecoder().decode([MolecularCinemaHero].self, from: data),
           !decoded.isEmpty {
            self.cinemaHeroes = decoded
            rebuildCinemaIndex(for: decoded)
        }
        if let tmData = try? Data(contentsOf: tmMembranesCacheURL),
           let decoded = try? JSONDecoder().decode([String].self, from: tmData),
           !decoded.isEmpty {
            self.tmMembranePdbs = Set(decoded)
        }
    }

    private func refreshWorkedCalculations(bust: Int) async {
        guard let url = URL(string: "\(Self.baseURL)/hub/data/worked-calculations.json?v=\(bust)") else { return }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            let decoded = try JSONDecoder().decode(RawWorkedCalculationsJSON.self, from: data)
            guard let map = decoded.episodes, !map.isEmpty else { return }
            self.workedCalculationsByDriveId = map
            if let encoded = try? JSONEncoder().encode(map) {
                try? encoded.write(to: workedCalcCacheURL, options: .atomic)
            }
        } catch {
            // Keep previously cached worked calculations when offline
        }
    }

    private func loadCachedWorkedCalculations() {
        guard let data = try? Data(contentsOf: workedCalcCacheURL),
              let decoded = try? JSONDecoder().decode([String: [WorkedCalculation]].self, from: data) else { return }
        self.workedCalculationsByDriveId = decoded
    }

    // MARK: - Fetch Transcript & Companion Study Kit

    func fetchTranscript(for driveId: String) async -> TranscriptDocument? {
        if let cached = OfflineStore.shared.cachedTranscript(for: driveId) {
            return cached
        }
        guard let encoded = driveId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(Self.baseURL)/hub/transcripts/\(encoded).json") else { return nil }
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let doc = try JSONDecoder().decode(TranscriptDocument.self, from: data)
            OfflineStore.shared.saveTranscript(doc, for: driveId)
            return doc
        } catch {
            return nil
        }
    }

    // MARK: - Disk Snapshot Persistence

    private func loadCachedSnapshot() {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let snap = try? JSONDecoder().decode(CatalogSnapshot.self, from: data),
              !snap.episodes.isEmpty else { return }
        let playable = snap.episodes.filter { ep in
            let hasGH = !(ep.ghUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            return hasGH || (!ep.driveId.hasPrefix("atlas-") && !ep.driveId.hasPrefix("trial-"))
        }
        guard !playable.isEmpty else { return }
        let validIds = Set(playable.map(\.driveId))
        self.channels = snap.channels.map { ch in
            var copy = ch
            copy.episodeIds = ch.episodeIds.filter { validIds.contains($0) }
            copy.episodeCount = copy.episodeIds.count
            return copy
        }
        self.episodes = playable
        self.lastSavedAt = snap.savedAt
        rebuildSeriesIndex(for: playable)
    }

    private func saveSnapshot(_ snap: CatalogSnapshot) {
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: cacheFileURL, options: .atomic)
        }
    }

    private static func parseDurationSeconds(from tag: String?) -> Double {
        guard let tag else { return 2400 }
        if let hm = tag.range(of: #"(\d+)\s*h\s*(\d+)\s*m"#, options: .regularExpression) {
            let sub = String(tag[hm])
            let nums = sub.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
            if nums.count >= 2 { return Double(nums[0] * 3600 + nums[1] * 60) }
        }
        if let mRange = tag.range(of: #"(\d+)\s*m\b"#, options: .regularExpression) {
            let sub = String(tag[mRange])
            if let mins = sub.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap({ Int($0) }).first {
                return Double(mins * 60)
            }
        }
        return 2400
    }
}
