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

    var formattedDuration: String {
        TimeFormatter.compactDuration(durationSeconds)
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

// MARK: - Cached Catalog Snapshot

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
