import Foundation

// MARK: - Hub & Channel Models

struct SectionCount: Codable, Hashable, Identifiable, Sendable {
    var id: String { pill }
    let pill: String
    let count: Int
}

struct SubjectChannel: Codable, Hashable, Identifiable, Sendable {
    var id: String { slug }
    let slug: String
    let title: String
    let label: String
    let subtitle: String
    let url: String
    let rss: String
    let coverUrl: String
    let accent: String
    var episodeCount: Int
    var episodeIds: [String]
    var sectionCounts: [SectionCount]
}

// MARK: - Scientific Citations, PDBs & Clinical Trial 4-Tab Dossier

struct EpisodeSource: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(title)|\(url ?? "")|\(detail ?? "")" }
    let title: String
    let url: String?
    let detail: String?
    let pmcUrl: String?
    let doiUrl: String?

    enum CodingKeys: String, CodingKey {
        case title, url, detail, pmc, doi, pmid, pmcUrl, doiUrl
    }

    init(title: String, url: String? = nil, detail: String? = nil, pmcUrl: String? = nil, doiUrl: String? = nil) {
        self.title = title
        self.url = url
        self.detail = detail
        self.pmcUrl = pmcUrl
        self.doiUrl = doiUrl
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let rawStr = try? single.decode(String.self) {
            self.title = rawStr
            self.url = nil
            self.detail = nil
            self.pmcUrl = nil
            self.doiUrl = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.title = (try? c.decode(String.self, forKey: .title)) ?? "Primary Source"
        let rawUrl = try? c.decode(String.self, forKey: .url)
        let pmid = try? c.decode(String.self, forKey: .pmid)
        let pmc = try? c.decode(String.self, forKey: .pmc)
        let doi = try? c.decode(String.self, forKey: .doi)

        if let pmcUrl = try? c.decode(String.self, forKey: .pmcUrl), !pmcUrl.isEmpty {
            self.pmcUrl = pmcUrl
        } else if let pmc, !pmc.isEmpty {
            let clean = pmc.uppercased().hasPrefix("PMC") ? pmc.uppercased() : "PMC\(pmc)"
            self.pmcUrl = "https://pmc.ncbi.nlm.nih.gov/articles/\(clean)/"
        } else {
            self.pmcUrl = nil
        }

        if let doiUrl = try? c.decode(String.self, forKey: .doiUrl), !doiUrl.isEmpty {
            self.doiUrl = doiUrl
        } else if let doi, !doi.isEmpty {
            self.doiUrl = doi.hasPrefix("http") ? doi : "https://doi.org/\(doi)"
        } else {
            self.doiUrl = nil
        }

        if let rawUrl, !rawUrl.isEmpty {
            self.url = rawUrl
        } else if let pmid, !pmid.isEmpty {
            self.url = "https://pubmed.ncbi.nlm.nih.gov/\(pmid)/"
        } else {
            self.url = self.pmcUrl ?? self.doiUrl
        }
        self.detail = try? c.decode(String.self, forKey: .detail)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(url, forKey: .url)
        try c.encodeIfPresent(detail, forKey: .detail)
        try c.encodeIfPresent(pmcUrl, forKey: .pmcUrl)
        try c.encodeIfPresent(doiUrl, forKey: .doiUrl)
    }
}

struct PdbStructure: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String?
    let method: String?
    let res: String?
    let pmid: String?
    let doi: String?

    var rcsbEntryURL: URL? { URL(string: "https://www.rcsb.org/structure/\(id)") }
    var molStar3DURL: URL? { URL(string: "https://www.rcsb.org/3d-view/\(id)") }
    var cinema3DURL: URL? { URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(id)") }
    var paperURL: URL? {
        if let pmid, !pmid.isEmpty { return URL(string: "https://pubmed.ncbi.nlm.nih.gov/\(pmid)/") }
        if let doi, !doi.isEmpty { return URL(string: doi.hasPrefix("http") ? doi : "https://doi.org/\(doi)") }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, title, method, res, pmid, doi
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let rawStr = try? single.decode(String.self) {
            self.id = rawStr.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            self.title = nil
            self.method = nil
            self.res = nil
            self.pmid = nil
            self.doi = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = ((try? c.decode(String.self, forKey: .id)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.title = try? c.decode(String.self, forKey: .title)
        self.method = try? c.decode(String.self, forKey: .method)
        self.res = try? c.decode(String.self, forKey: .res)
        if let pStr = try? c.decode(String.self, forKey: .pmid) {
            self.pmid = pStr
        } else if let pInt = try? c.decode(Int.self, forKey: .pmid) {
            self.pmid = String(pInt)
        } else {
            self.pmid = nil
        }
        self.doi = try? c.decode(String.self, forKey: .doi)
    }
}

struct TrialProtocolMeta: Codable, Hashable, Sendable {
    let nct: String?
    let nctUrl: String?
    let briefTitle: String?

    enum CodingKeys: String, CodingKey {
        case nct
        case nctUrl = "nct_url"
        case briefTitle = "brief_title"
    }
}

struct TrialChemistryMeta: Codable, Hashable, Sendable {
    let chemblId: String?
    let chemblUrl: String?

    enum CodingKeys: String, CodingKey {
        case chemblId = "chembl_id"
        case chemblUrl = "chembl_url"
    }
}

struct TrialForensicWarts: Codable, Hashable, Sendable {
    let alertLevel: String?
    let badgeLabel: String?
    let retractionAndRegulatoryRecord: String?
    let scientificAndProtocolMistakes: String?
    let drugSafetyAndPatientWarts: String?

    enum CodingKeys: String, CodingKey {
        case alertLevel = "alert_level"
        case badgeLabel = "badge_label"
        case retractionAndRegulatoryRecord = "retraction_and_regulatory_record"
        case scientificAndProtocolMistakes = "scientific_and_protocol_mistakes"
        case drugSafetyAndPatientWarts = "drug_safety_and_patient_warts"
    }
}

struct TrialDossier: Codable, Hashable, Sendable {
    let code: String?
    let wave: Int?
    let tier: String?
    let tierLabel: String?
    let compound: String?
    let codeName: String?
    let sponsor: String?
    let domainPill: String?
    let modality: String?
    let target: String?
    let transparencyGrade: String?
    let hasActiveComparator: Bool?
    let molecularLogic: String?
    let predecessorGraveyard: String?
    let preclinicalSummary: String?
    let comparatorAudit: String?
    let keyStipulations: String?
    let exclusionBlindspots: String?
    let falsificationCriteria: String?
    let forensicWarts: TrialForensicWarts?
    let chemistry: TrialChemistryMeta?
    let protocolMeta: TrialProtocolMeta?

    enum CodingKeys: String, CodingKey {
        case code, wave, tier, compound, sponsor, modality, target, chemistry
        case tierLabel = "tier_label"
        case codeName = "code_name"
        case domainPill = "domain_pill"
        case transparencyGrade = "transparency_grade"
        case hasActiveComparator = "has_active_comparator"
        case molecularLogic = "molecular_logic"
        case predecessorGraveyard = "predecessor_graveyard"
        case preclinicalSummary = "preclinical_and_phase12_summary"
        case comparatorAudit = "comparator_audit"
        case keyStipulations = "key_stipulations"
        case exclusionBlindspots = "exclusion_blindspots"
        case falsificationCriteria = "falsification_criteria"
        case forensicWarts = "forensic_warts"
        case protocolMeta = "protocol"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = try? c.decode(String.self, forKey: .code)
        self.wave = try? c.decode(Int.self, forKey: .wave)
        self.tier = try? c.decode(String.self, forKey: .tier)
        self.tierLabel = try? c.decode(String.self, forKey: .tierLabel)
        self.compound = try? c.decode(String.self, forKey: .compound)
        self.codeName = try? c.decode(String.self, forKey: .codeName)
        self.sponsor = try? c.decode(String.self, forKey: .sponsor)
        self.domainPill = try? c.decode(String.self, forKey: .domainPill)
        self.modality = try? c.decode(String.self, forKey: .modality)
        self.target = try? c.decode(String.self, forKey: .target)
        self.transparencyGrade = try? c.decode(String.self, forKey: .transparencyGrade)
        self.hasActiveComparator = try? c.decode(Bool.self, forKey: .hasActiveComparator)
        self.molecularLogic = try? c.decode(String.self, forKey: .molecularLogic)
        self.predecessorGraveyard = try? c.decode(String.self, forKey: .predecessorGraveyard)
        self.preclinicalSummary = try? c.decode(String.self, forKey: .preclinicalSummary)
        self.comparatorAudit = try? c.decode(String.self, forKey: .comparatorAudit)
        self.keyStipulations = Self.decodeFlexibleText(c, forKey: .keyStipulations)
        self.exclusionBlindspots = Self.decodeFlexibleText(c, forKey: .exclusionBlindspots)
        self.falsificationCriteria = Self.decodeFlexibleText(c, forKey: .falsificationCriteria)
        self.forensicWarts = try? c.decode(TrialForensicWarts.self, forKey: .forensicWarts)
        self.chemistry = try? c.decode(TrialChemistryMeta.self, forKey: .chemistry)
        self.protocolMeta = try? c.decode(TrialProtocolMeta.self, forKey: .protocolMeta)
    }

    private static func decodeFlexibleText(_ c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> String? {
        if let str = try? c.decode(String.self, forKey: key) { return str }
        if let arr = try? c.decode([String].self, forKey: key), !arr.isEmpty {
            return arr.joined(separator: " • ")
        }
        return nil
    }
}

// MARK: - Podcast Episode

struct PodcastEpisode: Codable, Hashable, Identifiable, Sendable {
    var id: String { driveId }
    let driveId: String
    var epNumber: Int?
    var title: String
    var description: String
    var durationSeconds: Double
    var ghUrl: String?
    var fallbackStreamUrl: String
    var coverUrl: String?
    var accentHex: String
    var primaryHub: String
    var channelTitle: String
    var carrdUrl: String?
    var kind: String?
    var rawTag: String?
    var pairedWith: String?
    var pairedTitle: String?
    var hubs: [String]
    var hubTitles: [String]
    var hubSectionMap: [String: String]
    var hubOrderMap: [String: Int]
    var sources: [EpisodeSource]
    var pdbs: [PdbStructure]
    var trial: TrialDossier?

    /// Splits composite 1,000+ character `"Headline — Abstract..."` labels cleanly so transport controls never get pushed off-screen.
    var splitTitle: (headline: String, overflow: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 120 else { return (trimmed, "") }
        for sep in [" — ", " – "] {
            if let range = trimmed.range(of: sep) {
                let prefixCount = trimmed.distance(from: trimmed.startIndex, to: range.lowerBound)
                if prefixCount >= 16 && prefixCount <= 185 {
                    let head = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let rest = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    return (head, rest)
                }
            }
        }
        return (trimmed, "")
    }

    var primaryRemoteStreamURL: URL? {
        if let ghUrl, !ghUrl.isEmpty, let u = URL(string: ghUrl) { return u }
        return URL(string: fallbackStreamUrl)
    }

    var shareURL: URL {
        let hubEnc = primaryHub.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? primaryHub
        let idEnc = driveId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? driveId
        return URL(string: "https://yorekms.github.io/deep-dive-podcasts/resonance/?hub=\(hubEnc)&driveId=\(idEnc)")
            ?? URL(string: "https://yorekms.github.io/deep-dive-podcasts/resonance/")!
    }

    var estudiaURL: URL? {
        let hubEnc = primaryHub.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? primaryHub
        let idEnc = driveId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? driveId
        return URL(string: "https://yorekms.github.io/deep-dive-podcasts/estudia/?hub=\(hubEnc)&ep=\(idEnc)")
    }

    var formattedDuration: String {
        TimeFormatter.compactDuration(durationSeconds)
    }

    /// Most specific series badge for display on episode cards and Now Playing (matches Web PWA v4.8 classification).
    var primarySeries: EpisodeSeries? {
        let k = (kind ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let tag = (rawTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tagLow = tag.lowercased()
        let secsLow = hubSectionMap.values.map { $0.lowercased() }

        if k == "debate" || tagLow.hasPrefix("debate") || tagLow.hasPrefix("paired debate") || (pairedWith?.isEmpty == false) {
            return .debates
        }
        if k == "one-angstrom-giants" || EpisodeSeries.matchesRegex(EpisodeSeries.reOneAngstromGiants, in: tag) {
            return .oneAngstromGiants
        }
        if k == "shoulders-of-giants" || EpisodeSeries.matchesRegex(EpisodeSeries.reShouldersPrefix, in: tag) {
            return .shouldersOfGiants
        }
        if k == "vice" || EpisodeSeries.matchesRegex(EpisodeSeries.reVice, in: tag) {
            return .vice
        }
        if k == "enhancement" || EpisodeSeries.matchesRegex(EpisodeSeries.reEnhancement, in: tag) {
            return .enhancement
        }
        if k == "one-medicine" || tagLow.hasPrefix("one medicine") {
            return .oneMedicine
        }
        if k == "clinical-cluster" || tagLow.hasPrefix("clinical cluster") {
            return .clinicalClusters
        }
        if k == "one-angstrom" || EpisodeSeries.matchesRegex(EpisodeSeries.reOneAngstromPrefix, in: tag) {
            return .oneAngstrom
        }
        if primaryHub == "clinical-trials" || trial != nil || k == "clinical-trial" || k == "clinical-trials" || EpisodeSeries.matchesRegex(EpisodeSeries.reClinicalTrialsAtlas, in: tag) {
            return .clinicalTrials
        }
        if k == "scientific-theory" || primaryHub == "scientific-theories" || EpisodeSeries.matchesRegex(EpisodeSeries.reScientificTheories, in: tag) {
            return .scientificTheories
        }
        if primaryHub == "characters" || tagLow.hasPrefix("notable characters") {
            return .notableCharacters
        }
        // Fallback to section membership for cross-hub signature series
        if secsLow.contains(where: { $0.contains("shoulders of giants") }) { return .shouldersOfGiants }
        if secsLow.contains(where: { $0.contains("one medicine") }) { return .oneMedicine }
        if secsLow.contains(where: { $0.contains("clinical cluster") }) { return .clinicalClusters }
        if secsLow.contains(where: { $0.contains("1-angstrom") || $0.contains("ångström") }) { return .oneAngstrom }
        return nil
    }
}

// MARK: - Curated Cross-Hub Series & Collections

enum EpisodeSeries: String, CaseIterable, Identifiable, Sendable {
    case shouldersOfGiants = "shoulders-of-giants"
    case oneMedicine = "one-medicine"
    case oneAngstrom = "one-angstrom"
    case oneAngstromGiants = "one-angstrom-giants"
    case clinicalClusters = "clinical-cluster"
    case debates = "debate"
    case vice = "vice"
    case enhancement = "enhancement"
    case scientificTheories = "scientific-theory"
    case notableCharacters = "notable-characters"
    case clinicalTrials = "clinical-trials"

    // Pre-compiled ICU regexes so filtering/rendering never recompiles regexes on the main thread
    static let reOneAngstromGiants = try? NSRegularExpression(pattern: #"one[-\s]+(?:å|a)ngstr(?:ö|o)m\s*(?:·\s*)?giants"#, options: [.caseInsensitive])
    static let reOneAngstrom = try? NSRegularExpression(pattern: #"(?:one|1)[-\s]+(?:å|a)ngstr(?:ö|o)m"#, options: [.caseInsensitive])
    static let reOneAngstromPrefix = try? NSRegularExpression(pattern: #"^(?:one|1)[-\s]+(?:å|a)ngstr(?:ö|o)m"#, options: [.caseInsensitive])
    static let reShouldersPrefix = try? NSRegularExpression(pattern: #"^shoulders?\s+of\s+giants"#, options: [.caseInsensitive])
    static let reVice = try? NSRegularExpression(pattern: #"biology,\s*humor\s*(?:&|and)\s*vice"#, options: [.caseInsensitive])
    static let reEnhancement = try? NSRegularExpression(pattern: #"no[-\s]+free[-\s]+lunch|^enhancement\b"#, options: [.caseInsensitive])
    static let reScientificTheories = try? NSRegularExpression(pattern: #"scientific\s+theories\s+atlas|epistemic\s+atlas"#, options: [.caseInsensitive])
    static let reClinicalTrialsAtlas = try? NSRegularExpression(pattern: #"clinical\s+trials?\s+atlas"#, options: [.caseInsensitive])

    static func matchesRegex(_ re: NSRegularExpression?, in text: String) -> Bool {
        guard let re, !text.isEmpty else { return false }
        return re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    var id: String { rawValue }

    var label: String {
        switch self {
        case .shouldersOfGiants: return "🏛️ Shoulders of Giants"
        case .oneMedicine: return "🐾 One Medicine"
        case .oneAngstrom: return "🔬 One Ångström"
        case .oneAngstromGiants: return "⚛️ One-Ångström Giants"
        case .clinicalClusters: return "🩺 Clinical Clusters"
        case .debates: return "⚔️ Paired Debates"
        case .vice: return "🎲 Biology, Humor & Vice"
        case .enhancement: return "⚡ Enhancement · No Free Lunch"
        case .scientificTheories: return "🧭 Scientific Theories"
        case .notableCharacters: return "♟️ Notable Characters"
        case .clinicalTrials: return "🧪 Clinical Trials"
        }
    }

    var badgeText: String {
        switch self {
        case .shouldersOfGiants: return "🏛️ Shoulders of Giants"
        case .oneMedicine: return "🐾 One Medicine"
        case .oneAngstrom: return "🔬 One Ångström"
        case .oneAngstromGiants: return "⚛️ One-Ångström Giants"
        case .clinicalClusters: return "🩺 Clinical Cluster"
        case .debates: return "⚔️ Debate"
        case .vice: return "🎲 Biology, Humor & Vice"
        case .enhancement: return "⚡ Enhancement · No Free Lunch"
        case .scientificTheories: return "🧭 Theory Atlas"
        case .notableCharacters: return "♟️ Notable Characters"
        case .clinicalTrials: return "🧪 Clinical Trial"
        }
    }

    var tintHex: String {
        switch self {
        case .shouldersOfGiants: return "#F59E0B"
        case .oneMedicine: return "#38BDF8"
        case .oneAngstrom: return "#2DD4BF"
        case .oneAngstromGiants: return "#F472B6"
        case .clinicalClusters: return "#FBBF24"
        case .debates: return "#C084FC"
        case .vice: return "#A3E635"
        case .enhancement: return "#FB7185"
        case .scientificTheories: return "#38BDF8"
        case .notableCharacters: return "#94A3B8"
        case .clinicalTrials: return "#10B981"
        }
    }

    func matches(_ ep: PodcastEpisode) -> Bool {
        let k = (ep.kind ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let tag = (ep.rawTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tagLow = tag.lowercased()
        let secsLow = ep.hubSectionMap.values.map { $0.lowercased() }

        switch self {
        case .shouldersOfGiants:
            return k == "shoulders-of-giants"
                || tagLow.contains("shoulders of giants")
                || secsLow.contains(where: { $0.contains("shoulders of giants") })
        case .oneMedicine:
            return k == "one-medicine"
                || tagLow.hasPrefix("one medicine")
                || secsLow.contains(where: { $0.contains("one medicine") })
        case .oneAngstrom:
            return k == "one-angstrom"
                || k == "one-angstrom-giants"
                || Self.matchesRegex(Self.reOneAngstrom, in: tag)
                || secsLow.contains(where: { $0.contains("1-angstrom") || $0.contains("ångström") })
        case .oneAngstromGiants:
            return k == "one-angstrom-giants"
                || Self.matchesRegex(Self.reOneAngstromGiants, in: tag)
        case .clinicalClusters:
            return k == "clinical-cluster"
                || tagLow.hasPrefix("clinical cluster")
                || secsLow.contains(where: { $0.contains("clinical cluster") })
        case .debates:
            return k == "debate"
                || tagLow.contains("debate")
                || (ep.pairedWith?.isEmpty == false)
        case .vice:
            return k == "vice"
                || Self.matchesRegex(Self.reVice, in: tag)
        case .enhancement:
            return k == "enhancement"
                || Self.matchesRegex(Self.reEnhancement, in: tag)
        case .scientificTheories:
            return k == "scientific-theory"
                || ep.primaryHub == "scientific-theories"
                || ep.hubs.contains("scientific-theories")
                || Self.matchesRegex(Self.reScientificTheories, in: tag)
        case .notableCharacters:
            return ep.primaryHub == "characters"
                || ep.hubs.contains("characters")
                || tagLow.hasPrefix("notable characters")
        case .clinicalTrials:
            return ep.primaryHub == "clinical-trials"
                || ep.trial != nil
                || k == "clinical-trial"
                || k == "clinical-trials"
                || Self.matchesRegex(Self.reClinicalTrialsAtlas, in: tag)
        }
    }
}

// MARK: - Transcript & Study Kit Models

struct VocabItem: Codable, Hashable, Identifiable, Sendable {
    var id: String { term }
    let term: String
    let meaning: String
}

struct QuizQuestion: Codable, Hashable, Identifiable, Sendable {
    var id: String { question }
    let question: String
    let options: [String]
    let correctIndex: Int
    let explanation: String?
}

struct StudyKit: Codable, Hashable, Sendable {
    let tldr: String?
    let whyItMatters: String?
    let keyTakeaways: [String]?
    let vocab: [VocabItem]?
    let quiz: [QuizQuestion]?
}

struct TranscriptTurn: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let speaker: String
    let startTime: Double
    let endTime: Double
    let text: String

    enum CodingKeys: String, CodingKey {
        case id, speaker, startTime, endTime, text
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let st = (try? c.decode(Double.self, forKey: .startTime)) ?? 0
        self.startTime = st
        self.endTime = (try? c.decode(Double.self, forKey: .endTime)) ?? (st + 12)
        self.speaker = (try? c.decode(String.self, forKey: .speaker)) ?? "Host"
        let rawText = (try? c.decode(String.self, forKey: .text)) ?? ""
        self.text = rawText.replacingOccurrences(of: #"<[^>]+>|\|[^|]+\|"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? "turn-\(Int(st * 10))"
    }
}

struct TranscriptDocument: Codable, Hashable, Sendable {
    let driveId: String?
    let title: String?
    let isWordLevelTranscript: Bool?
    let teenKit: StudyKit?
    let transcript: [TranscriptTurn]?
}

// MARK: - Worked Math & Spoken Calculations + Timestamped Audio Moments

struct WorkedCalculation: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(title)|\(timestampSec.map { Int($0) } ?? -1)" }
    let title: String
    let timestampSec: Double?
    let timestampLabel: String?
    let steps: [String]

    enum CodingKeys: String, CodingKey {
        case title, timestampSec, timestampLabel, steps
    }

    init(title: String, timestampSec: Double?, timestampLabel: String?, steps: [String]) {
        self.title = title
        self.timestampSec = timestampSec
        self.timestampLabel = timestampLabel
        self.steps = steps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.title = (try? c.decode(String.self, forKey: .title)) ?? "Worked Calculation"
        if let d = try? c.decode(Double.self, forKey: .timestampSec) {
            self.timestampSec = d
        } else if let i = try? c.decode(Int.self, forKey: .timestampSec) {
            self.timestampSec = Double(i)
        } else {
            self.timestampSec = nil
        }
        self.timestampLabel = try? c.decode(String.self, forKey: .timestampLabel)
        self.steps = (try? c.decode([String].self, forKey: .steps)) ?? []
    }
}

struct AudioMoment: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let driveId: String
    let episodeTitle: String
    let channelTitle: String
    let timestampSeconds: Double
    var speaker: String?
    var excerpt: String?
    var note: String?
    let createdAt: Date

    var formattedTimestamp: String {
        TimeFormatter.clock(timestampSeconds)
    }

    func formattedExportText(shareURL: URL?) -> String {
        var lines: [String] = []
        lines.append("“\(episodeTitle)” (\(channelTitle)) — \(formattedTimestamp)")
        if let excerpt, !excerpt.isEmpty {
            if let speaker, !speaker.isEmpty {
                lines.append("\(speaker): “\(excerpt)”")
            } else {
                lines.append("“\(excerpt)”")
            }
        }
        if let note, !note.isEmpty {
            lines.append("Note: \(note)")
        }
        if let shareURL {
            lines.append(shareURL.absoluteString)
        }
        return lines.joined(separator: "\n\n")
    }
}

// MARK: - 3D Molecular Cinema Heroes, 80 nm Showcases & 6-Archetype Mechanism Lab

struct MolecularCinemaHero: Codable, Hashable, Identifiable, Sendable {
    var id: String { slug }
    let ep: Int
    let slug: String
    let shortLabel: String
    let icon: String
    let isShowcase: Bool
    let hub: String
    let hubTitle: String
    let driveId: String
    let title: String
    let subtitle: String
    let pdbs: [String]
    let stageCount: Int

    enum CodingKeys: String, CodingKey {
        case ep, slug, shortLabel, icon, isShowcase, hub, hubTitle, driveId, title, subtitle, pdbs, stages, stageCount
    }

    private struct StageStub: Decodable {
        let id: String?
    }

    init(
        ep: Int,
        slug: String,
        shortLabel: String,
        icon: String,
        isShowcase: Bool,
        hub: String,
        hubTitle: String,
        driveId: String,
        title: String,
        subtitle: String,
        pdbs: [String],
        stageCount: Int = 0
    ) {
        self.ep = ep
        self.slug = slug
        self.shortLabel = shortLabel
        self.icon = icon
        self.isShowcase = isShowcase
        self.hub = hub
        self.hubTitle = hubTitle
        self.driveId = driveId
        self.title = title
        self.subtitle = subtitle
        self.pdbs = pdbs
        self.stageCount = stageCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ep = (try? c.decode(Int.self, forKey: .ep)) ?? 0
        self.slug = (try? c.decode(String.self, forKey: .slug)) ?? ""
        self.shortLabel = (try? c.decode(String.self, forKey: .shortLabel)) ?? "3D Molecule"
        self.icon = (try? c.decode(String.self, forKey: .icon)) ?? "🧬"
        self.isShowcase = (try? c.decode(Bool.self, forKey: .isShowcase)) ?? false
        self.hub = (try? c.decode(String.self, forKey: .hub)) ?? ""
        self.hubTitle = (try? c.decode(String.self, forKey: .hubTitle)) ?? "Molecular Cinema"
        self.driveId = (try? c.decode(String.self, forKey: .driveId)) ?? ""
        self.title = (try? c.decode(String.self, forKey: .title)) ?? self.shortLabel
        self.subtitle = (try? c.decode(String.self, forKey: .subtitle)) ?? ""
        let rawPdbs = (try? c.decode([String].self, forKey: .pdbs)) ?? []
        self.pdbs = rawPdbs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }.filter { !$0.isEmpty }
        if let sc = try? c.decode(Int.self, forKey: .stageCount) {
            self.stageCount = sc
        } else if let st = try? c.decode([StageStub].self, forKey: .stages) {
            self.stageCount = st.count
        } else {
            self.stageCount = 0
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ep, forKey: .ep)
        try c.encode(slug, forKey: .slug)
        try c.encode(shortLabel, forKey: .shortLabel)
        try c.encode(icon, forKey: .icon)
        try c.encode(isShowcase, forKey: .isShowcase)
        try c.encode(hub, forKey: .hub)
        try c.encode(hubTitle, forKey: .hubTitle)
        try c.encode(driveId, forKey: .driveId)
        try c.encode(title, forKey: .title)
        try c.encode(subtitle, forKey: .subtitle)
        try c.encode(pdbs, forKey: .pdbs)
        try c.encode(stageCount, forKey: .stageCount)
    }
}

struct MechanismLabRig: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let num: Int
    let season: Int
    let ep: Int
    let shortName: String
    let archetype: String
    let pdbs: [String]
    let peakSec: Double
    let peakMmss: String
    let cinemaSlug: String?
    let actionFilmId: String?

    enum CodingKeys: String, CodingKey {
        case id, num, season, ep, shortName, archetype, pdbs, peakSec, peakMmss, cinemaSlug, actionFilmId
    }

    init(
        id: String,
        num: Int = 0,
        season: Int = 1,
        ep: Int,
        shortName: String,
        archetype: String,
        pdbs: [String],
        peakSec: Double,
        peakMmss: String,
        cinemaSlug: String?,
        actionFilmId: String? = nil
    ) {
        self.id = id
        self.num = num
        self.season = season
        self.ep = ep
        self.shortName = shortName
        self.archetype = archetype
        self.pdbs = pdbs
        self.peakSec = peakSec
        self.peakMmss = peakMmss
        self.cinemaSlug = cinemaSlug
        self.actionFilmId = actionFilmId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.num = (try? c.decode(Int.self, forKey: .num)) ?? 0
        self.season = (try? c.decode(Int.self, forKey: .season)) ?? 1
        self.ep = (try? c.decode(Int.self, forKey: .ep)) ?? 0
        self.shortName = (try? c.decode(String.self, forKey: .shortName)) ?? self.id
        self.archetype = (try? c.decode(String.self, forKey: .archetype)) ?? "36-Frame Atomic Rig"
        if let arr = try? c.decode([String].self, forKey: .pdbs) {
            self.pdbs = arr.map { $0.uppercased() }.filter { $0.count == 4 }
        } else if let str = try? c.decode(String.self, forKey: .pdbs) {
            self.pdbs = MolecularPdbExtractor.extractCodes(from: str)
        } else {
            self.pdbs = []
        }
        self.peakSec = (try? c.decode(Double.self, forKey: .peakSec)) ?? 0
        self.peakMmss = (try? c.decode(String.self, forKey: .peakMmss)) ?? ""
        let rawSlug = (try? c.decode(String.self, forKey: .cinemaSlug))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cinemaSlug = (rawSlug?.isEmpty == false) ? rawSlug : nil
        let rawFilm = (try? c.decode(String.self, forKey: .actionFilmId))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.actionFilmId = (rawFilm?.isEmpty == false) ? rawFilm : nil
    }

    static let fallbackRigs: [MechanismLabRig] = [
        MechanismLabRig(
            id: "pol2_rna_sliding",
            num: 1,
            season: 1,
            ep: 2228,
            shortName: "RNA Pol II Slide (36f)",
            archetype: "Helical Translocation",
            pdbs: ["2E2H", "2E2I"],
            peakSec: 3192,
            peakMmss: "53:12",
            cinemaSlug: nil,
            actionFilmId: "film03_pol2"
        ),
        MechanismLabRig(
            id: "atp_synthase_rotary",
            num: 2,
            season: 1,
            ep: 3748,
            shortName: "ATP Synthase Rotor (36f)",
            archetype: "Rotary Motor",
            pdbs: ["5ARA", "6TT7"],
            peakSec: 1537,
            peakMmss: "25:37",
            cinemaSlug: "ep3748",
            actionFilmId: "film04_atp_synthase"
        ),
        MechanismLabRig(
            id: "cftr_atp_gate",
            num: 3,
            season: 1,
            ep: 2671,
            shortName: "CFTR ATP Gate (36f)",
            archetype: "Alternating-Access Gate",
            pdbs: ["5UAK", "6MSM", "8EIQ"],
            peakSec: 2007,
            peakMmss: "33:27",
            cinemaSlug: "showcase_cftr_airway_80nm",
            actionFilmId: "film01_cftr"
        ),
        MechanismLabRig(
            id: "snare_vesicle_fusion",
            num: 4,
            season: 1,
            ep: 1584,
            shortName: "SNARE Zipper (36f)",
            archetype: "Membrane Zipper",
            pdbs: ["5CCG", "1SFC"],
            peakSec: 1708,
            peakMmss: "28:28",
            cinemaSlug: "showcase_snare_vesicle_fusion_80nm",
            actionFilmId: "film02_snare"
        ),
        MechanismLabRig(
            id: "nav_inactivation_latch",
            num: 5,
            season: 1,
            ep: 1593,
            shortName: "Nav1.6 IFM Latch (36f)",
            archetype: "Voltage-Sensor Latch",
            pdbs: ["8FHD", "6KZO", "6KZP"],
            peakSec: 579,
            peakMmss: "09:39",
            cinemaSlug: nil,
            actionFilmId: "film07_nav16"
        ),
        MechanismLabRig(
            id: "groel_anfinsen_cage",
            num: 6,
            season: 1,
            ep: 4318,
            shortName: "GroEL–GroES Cage (36f)",
            archetype: "Allosteric Folding Cage",
            pdbs: ["1OEL", "1AON"],
            peakSec: 1433,
            peakMmss: "23:53",
            cinemaSlug: "showcase_groel_hsp70_hsp90_chaperones_80nm",
            actionFilmId: "film05_groel"
        )
    ]

    static func rig(forEpisode epNumber: Int?) -> MechanismLabRig? {
        guard let epNumber, epNumber > 0 else { return nil }
        return fallbackRigs.first { $0.ep == epNumber }
    }

    static func rig(forId id: String) -> MechanismLabRig? {
        fallbackRigs.first { $0.id == id }
    }
}

// MARK: - 1080p Molecular Action Cinema & Powers-of-Ten Multiscale Zooms

enum MolecularPdbExtractor {
    private static let pdbRegex = try? NSRegularExpression(pattern: #"\b[0-9][A-Z0-9]{3}\b"#)
    private static let yearRegex = try? NSRegularExpression(pattern: #"^(19|20)\d\d$"#)
    private static let allDigitsRegex = try? NSRegularExpression(pattern: #"^\d{4}$"#)

    static func extractCodes(from text: String) -> [String] {
        guard let pdbRegex, !text.isEmpty else { return [] }
        let upper = text.uppercased()
        let matches = pdbRegex.matches(in: upper, range: NSRange(upper.startIndex..., in: upper))
        var seen = Set<String>()
        var out: [String] = []
        for m in matches {
            guard let range = Range(m.range, in: upper) else { continue }
            let code = String(upper[range])
            let r = NSRange(code.startIndex..., in: code)
            if let yearRegex, yearRegex.firstMatch(in: code, range: r) != nil { continue }
            if let allDigitsRegex, allDigitsRegex.firstMatch(in: code, range: r) != nil { continue }
            if seen.insert(code).inserted {
                out.append(code)
            }
        }
        return out
    }
}

struct MolecularLegendItem: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(hex)-\(label)" }
    let hex: String
    let label: String
}

struct ActionFilmPodcastRef: Codable, Hashable, Sendable {
    let ep: Int?
    let title: String?
    let peakSec: Double?
    let peakMmss: String?

    enum CodingKeys: String, CodingKey {
        case ep, title
        case peakSec = "peak_sec"
        case peakMmss = "peak_mmss"
    }
}

struct ActionFilmShot: Codable, Hashable, Identifiable, Sendable {
    var id: Int { shotNum }
    let shotNum: Int
    let startSec: Double
    let durationSec: Double
    let act: String
    let scale: String
    let badge: String
    let caption: String
    let curiousNote: String
    let expertNote: String

    enum CodingKeys: String, CodingKey {
        case shotNum = "shot_num"
        case startSec = "start_sec"
        case durationSec = "duration_sec"
        case act, scale, badge, caption
        case curiousNote = "curious_note"
        case expertNote = "expert_note"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.shotNum = (try? c.decode(Int.self, forKey: .shotNum)) ?? 1
        self.startSec = (try? c.decode(Double.self, forKey: .startSec)) ?? 0
        self.durationSec = (try? c.decode(Double.self, forKey: .durationSec)) ?? 10
        self.act = (try? c.decode(String.self, forKey: .act)) ?? "Shot \(self.shotNum)"
        self.scale = (try? c.decode(String.self, forKey: .scale)) ?? ""
        self.badge = (try? c.decode(String.self, forKey: .badge)) ?? ""
        self.caption = (try? c.decode(String.self, forKey: .caption)) ?? ""
        self.curiousNote = (try? c.decode(String.self, forKey: .curiousNote)) ?? self.caption
        self.expertNote = (try? c.decode(String.self, forKey: .expertNote)) ?? ""
    }
}

struct ActionCinemaFilm: Codable, Hashable, Identifiable, Sendable {
    static let baseURL = "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/action-cinema/"

    enum Cut: String, CaseIterable, Identifiable, Sendable {
        case hudOpenAI = "hud_openai"
        case cleanOpenAI = "clean_openai"
        case hudNLM = "hud_nlm"
        case cleanNLM = "clean_nlm"

        var id: String { rawValue }
        var shortLabel: String {
            switch self {
            case .hudOpenAI: return "🔬 HUD · Doc VO"
            case .cleanOpenAI: return "🎬 Clean · Doc VO"
            case .hudNLM: return "🔬 HUD · Podcast"
            case .cleanNLM: return "🎬 Clean · Podcast"
            }
        }
    }

    let id: String
    let season: Int
    let seasonNum: Int
    let status: String
    let icon: String
    let shortTitle: String
    let title: String
    let subtitle: String
    let archetype: String
    let durationSec: Double
    let tierBadge: String
    let pdbs: [String]
    let mechId: String?
    let cinemaSlug: String?
    let podcast: ActionFilmPodcastRef?
    let poster: String?
    let captionsVtt: String?
    let videos: [String: String]
    let legend: [MolecularLegendItem]
    let shots: [ActionFilmShot]

    enum CodingKeys: String, CodingKey {
        case id, season, status, icon, title, subtitle, archetype, pdbs, podcast, poster, videos, legend, shots
        case seasonNum = "season_num"
        case shortTitle = "short_title"
        case durationSec = "duration_sec"
        case tierBadge = "tier_badge"
        case mechId = "mech_id"
        case cinemaSlug = "cinema_slug"
        case captionsVtt = "captions_vtt"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.season = (try? c.decode(Int.self, forKey: .season)) ?? 1
        self.seasonNum = (try? c.decode(Int.self, forKey: .seasonNum)) ?? 0
        self.status = (try? c.decode(String.self, forKey: .status)) ?? "live"
        self.icon = (try? c.decode(String.self, forKey: .icon)) ?? "🎬"
        let rawTitle = (try? c.decode(String.self, forKey: .title)) ?? self.id
        self.title = rawTitle
        self.shortTitle = (try? c.decode(String.self, forKey: .shortTitle)) ?? rawTitle
        self.subtitle = (try? c.decode(String.self, forKey: .subtitle)) ?? ""
        self.archetype = (try? c.decode(String.self, forKey: .archetype)) ?? ""
        self.durationSec = (try? c.decode(Double.self, forKey: .durationSec)) ?? 60
        self.tierBadge = (try? c.decode(String.self, forKey: .tierBadge)) ?? "1080p IMAX"
        let rawPdbs = (try? c.decode([String].self, forKey: .pdbs)) ?? []
        self.pdbs = rawPdbs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }.filter { $0.count == 4 }
        let rawMech = (try? c.decode(String.self, forKey: .mechId))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mechId = (rawMech?.isEmpty == false) ? rawMech : nil
        let rawSlug = (try? c.decode(String.self, forKey: .cinemaSlug))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cinemaSlug = (rawSlug?.isEmpty == false) ? rawSlug : nil
        self.podcast = try? c.decode(ActionFilmPodcastRef.self, forKey: .podcast)
        self.poster = try? c.decode(String.self, forKey: .poster)
        self.captionsVtt = try? c.decode(String.self, forKey: .captionsVtt)
        self.videos = (try? c.decode([String: String].self, forKey: .videos)) ?? [:]
        if let structured = try? c.decode([MolecularLegendItem].self, forKey: .legend) {
            self.legend = structured
        } else if let pairs = try? c.decode([[String]].self, forKey: .legend) {
            self.legend = pairs.compactMap { arr in
                guard arr.count >= 2 else { return nil }
                return MolecularLegendItem(hex: arr[0], label: arr[1])
            }
        } else {
            self.legend = []
        }
        self.shots = (try? c.decode([ActionFilmShot].self, forKey: .shots)) ?? []
    }

    var compactChipTitle: String {
        let head = shortTitle.components(separatedBy: ":").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? shortTitle
        if head.count > 26 { return String(head.prefix(24)) + "…" }
        return head
    }

    var availableCuts: [Cut] {
        Cut.allCases.filter { !(videos[$0.rawValue]?.isEmpty ?? true) }
    }

    func videoURL(for cut: Cut) -> URL? {
        if let str = videos[cut.rawValue], !str.isEmpty, let u = URL(string: str) { return u }
        for fallback in Cut.allCases {
            if let str = videos[fallback.rawValue], !str.isEmpty, let u = URL(string: str) { return u }
        }
        return nil
    }

    var posterURL: URL? {
        guard let poster, !poster.isEmpty else { return nil }
        if poster.hasPrefix("http") { return URL(string: poster) }
        return URL(string: Self.baseURL + poster)
    }

    var captionsURL: URL? {
        guard let captionsVtt, !captionsVtt.isEmpty else { return nil }
        if captionsVtt.hasPrefix("http") { return URL(string: captionsVtt) }
        return URL(string: Self.baseURL + captionsVtt)
    }
}

struct PowersOfTenShot: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(t)-\(title)" }
    let t: Double
    let rung: String
    let title: String

    enum CodingKeys: String, CodingKey {
        case t, rung, title
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.t = (try? c.decode(Double.self, forKey: .t)) ?? 0
        self.rung = (try? c.decode(String.self, forKey: .rung)) ?? ""
        self.title = (try? c.decode(String.self, forKey: .title)) ?? ""
    }
}

struct PowersOfTenEpisode: Codable, Hashable, Identifiable, Sendable {
    static let baseURL = "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/powers-of-ten/"

    enum Cut: String, CaseIterable, Identifiable, Sendable {
        case hud = "hud"
        case clean = "clean"

        var id: String { rawValue }
        var shortLabel: String {
            switch self {
            case .hud: return "🔬 HUD + Log Scale"
            case .clean: return "🎬 Clean Master"
            }
        }
    }

    let id: String
    let num: Int
    let organ: String
    let icon: String
    let title: String
    let subtitle: String
    let span: String
    let durationSec: Double
    let status: String
    let poster: String?
    let captionsVtt: String?
    let dataSources: [String]
    let shots: [PowersOfTenShot]
    let videos: [String: String]

    enum CodingKeys: String, CodingKey {
        case id, num, organ, icon, title, subtitle, span, status, poster, shots, videos
        case durationSec = "duration_sec"
        case captionsVtt = "captions_vtt"
        case dataSources = "data_sources"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? ""
        self.num = (try? c.decode(Int.self, forKey: .num)) ?? 0
        self.organ = (try? c.decode(String.self, forKey: .organ)) ?? "Powers of Ten"
        self.icon = (try? c.decode(String.self, forKey: .icon)) ?? "🔭"
        self.title = (try? c.decode(String.self, forKey: .title)) ?? self.organ
        self.subtitle = (try? c.decode(String.self, forKey: .subtitle)) ?? ""
        self.span = (try? c.decode(String.self, forKey: .span)) ?? "100 μm → 1 Å"
        self.durationSec = (try? c.decode(Double.self, forKey: .durationSec)) ?? 75
        self.status = (try? c.decode(String.self, forKey: .status)) ?? "live"
        self.poster = try? c.decode(String.self, forKey: .poster)
        self.captionsVtt = try? c.decode(String.self, forKey: .captionsVtt)
        self.dataSources = (try? c.decode([String].self, forKey: .dataSources)) ?? []
        self.shots = (try? c.decode([PowersOfTenShot].self, forKey: .shots)) ?? []
        self.videos = (try? c.decode([String: String].self, forKey: .videos)) ?? [:]
    }

    var extractedPdbs: [String] {
        let blob = (dataSources + shots.map { "\($0.title) \($0.rung)" } + [subtitle]).joined(separator: " ")
        return MolecularPdbExtractor.extractCodes(from: blob)
    }

    var availableCuts: [Cut] {
        Cut.allCases.filter { !(videos[$0.rawValue]?.isEmpty ?? true) }
    }

    func videoURL(for cut: Cut) -> URL? {
        if let str = videos[cut.rawValue], !str.isEmpty, let u = URL(string: str) { return u }
        for fallback in Cut.allCases {
            if let str = videos[fallback.rawValue], !str.isEmpty, let u = URL(string: str) { return u }
        }
        return nil
    }

    var posterURL: URL? {
        guard let poster, !poster.isEmpty else { return nil }
        if poster.hasPrefix("http") { return URL(string: poster) }
        return URL(string: Self.baseURL + poster)
    }

    var captionsURL: URL? {
        guard let captionsVtt, !captionsVtt.isEmpty else { return nil }
        if captionsVtt.hasPrefix("http") { return URL(string: captionsVtt) }
        return URL(string: Self.baseURL + captionsVtt)
    }
}

enum VideoCatalogTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case action = "Action Cinema"
    case powers = "Powers of Ten"
    var id: String { rawValue }
}

// MARK: - Spoken Molecular Graph Models (hub/molecular-graph/episode-index.json)

enum AnyCodableValue: Decodable, Hashable, Sendable {
    case string(String)
    case double(Double)
    case int(Int)
    case array([AnyCodableValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .string(s) }
        else if let i = try? c.decode(Int.self) { self = .int(i) }
        else if let d = try? c.decode(Double.self) { self = .double(d) }
        else if let a = try? c.decode([AnyCodableValue].self) { self = .array(a) }
        else { self = .null }
    }

    var stringValue: String {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        default: return ""
        }
    }

    var doubleValue: Double {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        case .string(let s): return Double(s) ?? 0
        default: return 0
        }
    }

    var intValue: Int {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        case .string(let s): return Int(s) ?? 0
        default: return 0
        }
    }

    var stringArrayValue: [String] {
        if case .array(let arr) = self {
            return arr.map(\.stringValue).filter { !$0.isEmpty }
        }
        return []
    }
}

struct MolecularGraphIndexResponse: Decodable, Sendable {
    let schema: String?
    let generated: String?
    let episodes: [String: EpisodeMolecularGraph]
}

struct EpisodeMolecularGraph: Decodable, Hashable, Sendable {
    let p: [String]?                 // Verified PDB IDs
    let th: [String]?                // Biophysical themes: pocket, residue, ph, viscosity, debate
    let hs: [[AnyCodableValue]]?     // [tSec, category, pdbId, quoteSnippet, [residues]]
    let br: [[AnyCodableValue]]?     // [otherDriveId, otherHub, otherEpNum, [sharedPdbs], otherTitle, isCrossHub, kind]

    struct SpokenHotspot: Identifiable, Hashable, Sendable {
        let id: String
        let timeSec: Double
        let category: String
        let pdbId: String
        let quote: String
        let residues: [String]
    }

    struct MolecularBridge: Identifiable, Hashable, Sendable {
        let id: String
        let otherDriveId: String
        let otherHub: String
        let otherEp: Int
        let sharedPdbs: [String]
        let title: String
        let isCrossHub: Bool
        let kind: String
    }

    var verifiedPdbs: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in (p ?? []) {
            let pid = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if pid.count == 4, seen.insert(pid).inserted {
                out.append(pid)
            }
        }
        return out
    }

    var parsedHotspots: [SpokenHotspot] {
        (hs ?? []).enumerated().compactMap { idx, row in
            guard row.count >= 4 else { return nil }
            let residues = row.count >= 5 ? row[4].stringArrayValue : []
            return SpokenHotspot(
                id: "hs-\(idx)-\(Int(row[0].doubleValue))",
                timeSec: max(0, row[0].doubleValue),
                category: row[1].stringValue.lowercased(),
                pdbId: row[2].stringValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                quote: row[3].stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                residues: residues
            )
        }
    }

    var parsedBridges: [MolecularBridge] {
        (br ?? []).enumerated().compactMap { idx, row in
            guard row.count >= 5 else { return nil }
            let otherId = row[0].stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !otherId.isEmpty else { return nil }
            let isCross = row.count >= 6 ? (row[5].intValue != 0) : false
            let kind = row.count >= 7 ? row[6].stringValue.lowercased() : "shared-pdb"
            return MolecularBridge(
                id: "br-\(idx)-\(otherId)",
                otherDriveId: otherId,
                otherHub: row[1].stringValue,
                otherEp: row[2].intValue,
                sharedPdbs: row[3].stringArrayValue.map { $0.uppercased() },
                title: row[4].stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                isCrossHub: isCross,
                kind: kind
            )
        }
    }

    var totalItemCount: Int {
        (hs?.count ?? 0) + (br?.count ?? 0)
    }
}

struct MolecularViewerTarget: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case actionFilm(ActionCinemaFilm)
        case powersOfTen(PowersOfTenEpisode)
        case videoCatalog(tab: VideoCatalogTab)
        case studio(tab: String?, m: String?)
        case hero(slug: String, label: String, isShowcase: Bool)
        case mechanism(MechanismLabRig)
        case pdb(id: String, allPdbs: [String], title: String)
        case pocketLab(pdbId: String, title: String, pH: Double?, viscosityCp: Double?)
        case cinemaLibrary
        case atlasLibrary
    }

    let kind: Kind
    let driveId: String?
    let epNumber: Int?

    var id: String {
        switch kind {
        case .actionFilm(let film): return "action:\(film.id)|\(driveId ?? "")"
        case .powersOfTen(let pot): return "powers:\(pot.id)|\(driveId ?? "")"
        case .videoCatalog(let tab): return "videoCatalog:\(tab.rawValue)|\(driveId ?? "")"
        case .studio(let tab, let m): return "studio:\(tab ?? ""):\(m ?? "")|\(driveId ?? "")"
        case .hero(let slug, _, _): return "hero:\(slug)|\(driveId ?? "")"
        case .mechanism(let rig): return "mech:\(rig.id)|\(driveId ?? "")"
        case .pdb(let pdbId, _, _): return "pdb:\(pdbId)|\(driveId ?? "")"
        case .pocketLab(let pdbId, _, _, _): return "pocket:\(pdbId.uppercased())|\(driveId ?? "")"
        case .cinemaLibrary: return "cinemaLibrary|\(driveId ?? "")"
        case .atlasLibrary: return "atlasLibrary|\(driveId ?? "")"
        }
    }

    var isMechanism: Bool {
        if case .mechanism = kind { return true }
        return false
    }

    var isStudio: Bool {
        if case .studio = kind { return true }
        return false
    }

    var isPocketLab: Bool {
        if case .pocketLab = kind { return true }
        return false
    }

    var isNativeVideo: Bool {
        switch kind {
        case .actionFilm, .powersOfTen: return true
        default: return false
        }
    }

    var isVideoCatalog: Bool {
        if case .videoCatalog = kind { return true }
        return false
    }

    var displayTitle: String {
        switch kind {
        case .actionFilm(let film):
            return "\(film.icon) \(film.compactChipTitle)"
        case .powersOfTen(let pot):
            return "\(pot.icon) \(pot.organ)"
        case .videoCatalog(let tab):
            return tab == .action ? "🎬 Action Cinema (100)" : "🔭 Powers of Ten (87)"
        case .studio:
            return "✨ Molecular Studio"
        case .hero(_, let label, let isShowcase):
            return isShowcase ? "🧱 \(label)" : "⚛️ \(label)"
        case .mechanism(let rig):
            return "🧪 \(rig.shortName)"
        case .pdb(let pdbId, _, _):
            return "🧬 PDB \(pdbId)"
        case .pocketLab(let pdbId, _, _, _):
            return "🧲 Pocket Lab · \(pdbId.uppercased())"
        case .cinemaLibrary:
            return "🌌 Molecular Cinema"
        case .atlasLibrary:
            return "📖 1,604-PDB Atlas"
        }
    }

    /// Always passes embed=1&native=1&no_ga=1 so every WKWebView page disables GA4/GTM and hides outbound links.
    var embedURL: URL {
        let basePrivacyItems = [
            URLQueryItem(name: "embed", value: "1"),
            URLQueryItem(name: "native", value: "1"),
            URLQueryItem(name: "no_ga", value: "1")
        ]
        switch kind {
        case .actionFilm(let film):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/studio/")!
            comps.queryItems = basePrivacyItems + [
                URLQueryItem(name: "m", value: film.id),
                URLQueryItem(name: "mode", value: "action")
            ]
            return comps.url!
        case .powersOfTen(let pot):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/powers-of-ten/")!
            comps.queryItems = basePrivacyItems + [URLQueryItem(name: "ep", value: pot.id)]
            return comps.url!
        case .videoCatalog(let tab):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/studio/")!
            comps.queryItems = basePrivacyItems + [
                URLQueryItem(name: "tab", value: tab == .action ? "action" : "powers")
            ]
            return comps.url!
        case .studio(let tab, let m):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/studio/")!
            var items = basePrivacyItems
            if let tab, !tab.isEmpty { items.append(URLQueryItem(name: "tab", value: tab)) }
            if let m, !m.isEmpty { items.append(URLQueryItem(name: "m", value: m)) }
            comps.queryItems = items
            return comps.url!
        case .mechanism(let rig):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/mechanism-lab/")!
            comps.queryItems = basePrivacyItems + [
                URLQueryItem(name: "m", value: rig.id)
            ]
            return comps.url!
        case .hero(let slug, _, _):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/")!
            var items = basePrivacyItems + [
                URLQueryItem(name: "slug", value: slug)
            ]
            if let driveId, !driveId.isEmpty {
                items.append(URLQueryItem(name: "driveId", value: driveId))
            }
            comps.queryItems = items
            return comps.url!
        case .pdb(let pdbId, let allPdbs, let title):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/")!
            var items = basePrivacyItems + [
                URLQueryItem(name: "pdb", value: pdbId.uppercased())
            ]
            if !allPdbs.isEmpty {
                items.append(URLQueryItem(name: "pdbs", value: allPdbs.prefix(8).joined(separator: ",")))
            }
            if !title.isEmpty {
                items.append(URLQueryItem(name: "title", value: String(title.prefix(90))))
            }
            if let driveId, !driveId.isEmpty {
                items.append(URLQueryItem(name: "driveId", value: driveId))
            }
            comps.queryItems = items
            return comps.url!
        case .pocketLab(let pdbId, _, let pH, let viscosityCp):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/pocket-lab/")!
            var items = basePrivacyItems
            let cleanPdb = pdbId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if cleanPdb.count == 4 {
                items.append(URLQueryItem(name: "pdb", value: cleanPdb))
            }
            if let driveId, !driveId.isEmpty {
                items.append(URLQueryItem(name: "driveId", value: driveId))
            }
            if let pH {
                items.append(URLQueryItem(name: "ph", value: String(format: "%.2f", pH)))
            }
            if let viscosityCp {
                items.append(URLQueryItem(name: "visc", value: String(format: "%.1f", viscosityCp)))
            }
            comps.queryItems = items
            return comps.url!
        case .atlasLibrary:
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/")!
            var items = basePrivacyItems + [
                URLQueryItem(name: "mode", value: "atlas")
            ]
            if let driveId, !driveId.isEmpty {
                items.append(URLQueryItem(name: "driveId", value: driveId))
            }
            comps.queryItems = items
            return comps.url!
        case .cinemaLibrary:
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/")!
            var items = basePrivacyItems
            if let driveId, !driveId.isEmpty {
                items.append(URLQueryItem(name: "driveId", value: driveId))
            }
            comps.queryItems = items
            return comps.url!
        }
    }

    var standaloneURL: URL {
        switch kind {
        case .actionFilm(let film):
            let enc = film.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? film.id
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/studio/?m=\(enc)&mode=action")!
        case .powersOfTen(let pot):
            let enc = pot.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? pot.id
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/powers-of-ten/?ep=\(enc)")!
        case .videoCatalog(let tab):
            return URL(string: tab == .action
                ? "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/action-cinema/"
                : "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/powers-of-ten/")!
        case .studio(let tab, let m):
            var comps = URLComponents(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/studio/")!
            var items: [URLQueryItem] = []
            if let tab, !tab.isEmpty { items.append(URLQueryItem(name: "tab", value: tab)) }
            if let m, !m.isEmpty { items.append(URLQueryItem(name: "m", value: m)) }
            if !items.isEmpty { comps.queryItems = items }
            return comps.url!
        case .mechanism(let rig):
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/mechanism-lab/?m=\(rig.id)")!
        case .hero(let slug, _, _):
            let enc = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? slug
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?slug=\(enc)")!
        case .pdb(let pdbId, _, _):
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(pdbId.uppercased())")!
        case .pocketLab(let pdbId, _, _, _):
            let cleanPdb = pdbId.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if cleanPdb.count == 4 {
                return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/pocket-lab/?pdb=\(cleanPdb)")!
            }
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/pocket-lab/")!
        case .atlasLibrary:
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?mode=atlas")!
        case .cinemaLibrary:
            return URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/")!
        }
    }
}

// MARK: - Listening History & Cached Catalog Snapshot

struct ListeningHistoryEntry: Codable, Hashable, Identifiable, Sendable {
    var id: String { driveId }
    let driveId: String
    let lastPlayedAt: Date
}

struct CatalogSnapshot: Codable {
    let savedAt: Date
    let channels: [SubjectChannel]
    let episodes: [PodcastEpisode]
}

// MARK: - Shared Formatting Helpers

enum TimeFormatter {
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func compactDuration(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "40m" }
        let mins = max(1, Int((seconds / 60.0).rounded()))
        if mins >= 60 {
            let h = mins / 60
            let rem = mins % 60
            return rem > 0 ? "\(h)h \(rem)m" : "\(h)h"
        }
        return "\(mins)m"
    }
}
