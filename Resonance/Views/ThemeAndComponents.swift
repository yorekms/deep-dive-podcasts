import SwiftUI

enum ResonancePalette {
    static let background = Color(red: 0.043, green: 0.059, blue: 0.090)     // #0B0F17
    static let card = Color(red: 0.067, green: 0.094, blue: 0.153)           // #111827
    static let cardElevated = Color(red: 0.098, green: 0.133, blue: 0.208)   // #192235
    static let border = Color(red: 0.157, green: 0.208, blue: 0.298)         // #28354C
    static let cyan = Color(red: 0.024, green: 0.714, blue: 0.831)           // #06B6D4
    static let emerald = Color(red: 0.063, green: 0.725, blue: 0.506)        // #10B981
    static let amber = Color(red: 0.961, green: 0.620, blue: 0.043)          // #F59E0B
    static let purple = Color(red: 0.659, green: 0.333, blue: 0.969)         // #A855F7
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (6, 182, 212)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

// MARK: - Auto-Extracted NCT / PDB / PMID Quick-Jump Chips

struct ScientificCitationText: View {
    let text: String
    var knownPdbs: [PdbStructure] = []

    private static let reNCT = try? NSRegularExpression(pattern: #"\bNCT\d{8}\b"#, options: [.caseInsensitive])
    private static let rePDB = try? NSRegularExpression(pattern: #"\bPDB\s*[:#=-]?\s*([1-9][A-Za-z0-9]{3})\b"#, options: [.caseInsensitive])
    private static let rePMID = try? NSRegularExpression(pattern: #"\bPMID[:\s]+(\d{5,9})\b"#, options: [.caseInsensitive])
    private static let rePMC = try? NSRegularExpression(pattern: #"\bPMC\d{5,9}\b"#, options: [.caseInsensitive])

    private struct ExtractedLink: Identifiable, Hashable {
        var id: String { "\(label)|\(url.absoluteString)" }
        let label: String
        let url: URL
        let tint: String
    }

    private var extractedLinks: [ExtractedLink] {
        var results: [ExtractedLink] = []
        var seen = Set<String>()

        func appendUnique(_ label: String, _ urlStr: String, _ tint: String) {
            guard !seen.contains(label), let u = URL(string: urlStr) else { return }
            seen.insert(label)
            results.append(ExtractedLink(label: label, url: u, tint: tint))
        }

        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        // 1. NCT IDs (e.g., NCT04620733)
        if let re = Self.reNCT {
            for m in re.matches(in: text, range: fullRange) {
                let code = ns.substring(with: m.range).uppercased()
                appendUnique("\(code) ↗", "https://clinicaltrials.gov/study/\(code)", "emerald")
            }
        }

        // 2. Explicit PDB codes (e.g., PDB 8HUO) + episode's known PDBs mentioned in text
        if let re = Self.rePDB {
            for m in re.matches(in: text, range: fullRange) where m.numberOfRanges > 1 {
                let pdb = ns.substring(with: m.range(at: 1)).uppercased()
                appendUnique("PDB \(pdb) ↗", "https://www.rcsb.org/structure/\(pdb)", "cyan")
            }
        }
        for p in knownPdbs where !p.id.isEmpty && text.localizedCaseInsensitiveContains(p.id) {
            appendUnique("PDB \(p.id) ↗", "https://www.rcsb.org/structure/\(p.id)", "cyan")
        }

        // 3. PMIDs & PMCs
        if let re = Self.rePMID {
            for m in re.matches(in: text, range: fullRange) where m.numberOfRanges > 1 {
                let pmid = ns.substring(with: m.range(at: 1))
                appendUnique("PMID \(pmid) ↗", "https://pubmed.ncbi.nlm.nih.gov/\(pmid)/", "amber")
            }
        }
        if let re = Self.rePMC {
            for m in re.matches(in: text, range: fullRange) {
                let pmc = ns.substring(with: m.range).uppercased()
                appendUnique("\(pmc) ↗", "https://pmc.ncbi.nlm.nih.gov/articles/\(pmc)/", "emerald")
            }
        }
        return results
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(Color(white: 0.88))
                .fixedSize(horizontal: false, vertical: true)

            let links = extractedLinks
            if !links.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(links) { item in
                            Link(destination: item.url) {
                                Text(item.label)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(chipColor(item.tint).opacity(0.18))
                                    .foregroundStyle(chipColor(item.tint))
                                    .overlay(
                                        Capsule().stroke(chipColor(item.tint).opacity(0.45), lineWidth: 1)
                                    )
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
        }
    }

    private func chipColor(_ name: String) -> Color {
        switch name {
        case "emerald": return ResonancePalette.emerald
        case "amber": return ResonancePalette.amber
        default: return ResonancePalette.cyan
        }
    }
}

// MARK: - Reusable 4-Tab Clinical Trial Dossier Card

struct TrialDossierView: View {
    let episode: PodcastEpisode
    let dossier: TrialDossier
    @State private var selectedTab: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("🧪 CLINICAL TRIAL PROTOCOL DOSSIER · \(dossier.code ?? "ATLAS")")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.emerald)
                    Text("\(dossier.compound ?? episode.splitTitle.headline)\(dossier.codeName.map { " (\($0))" } ?? "")")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    if let sponsor = dossier.sponsor, !sponsor.isEmpty {
                        Text([sponsor, dossier.modality].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                if let code = dossier.code,
                   let atlasURL = URL(string: "https://yorekms.github.io/deep-dive-podcasts/clinical-trials/?trial=\(code)") {
                    Link(destination: atlasURL) {
                        Label("Web Atlas", systemImage: "arrow.up.right.square")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(ResonancePalette.emerald.opacity(0.2))
                            .foregroundStyle(ResonancePalette.emerald)
                            .clipShape(Capsule())
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    dossierTabPill(0, "1. Compound & PDB Logic")
                    dossierTabPill(1, "2. Predecessor Graveyard")
                    dossierTabPill(2, "3. Comparator Audit")
                    dossierTabPill(3, "4. Stipulations & Falsification")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                switch selectedTab {
                case 0:
                    if let logic = dossier.molecularLogic, !logic.isEmpty {
                        ScientificCitationText(text: logic, knownPdbs: episode.pdbs)
                    }
                    if let pre = dossier.preclinicalSummary, !pre.isEmpty {
                        Divider().overlay(ResonancePalette.border)
                        Text("PRECLINICAL & PHASE 1/2 FOUNDATION")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(ResonancePalette.cyan)
                        ScientificCitationText(text: pre, knownPdbs: episode.pdbs)
                    }
                case 1:
                    ScientificCitationText(
                        text: dossier.predecessorGraveyard ?? "See Sources & Episode Overview for ancestor trial postmortems.",
                        knownPdbs: episode.pdbs
                    )
                case 2:
                    ScientificCitationText(
                        text: dossier.comparatorAudit ?? "See Sources & Episode Overview for comparator arm architecture.",
                        knownPdbs: episode.pdbs
                    )
                default:
                    if let stip = dossier.keyStipulations, !stip.isEmpty {
                        Text("KEY PROTOCOL STIPULATIONS")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(ResonancePalette.emerald)
                        ScientificCitationText(text: stip, knownPdbs: episode.pdbs)
                    }
                    if let blind = dossier.exclusionBlindspots, !blind.isEmpty {
                        Divider().overlay(ResonancePalette.border)
                        Text("EXCLUSION BLINDSPOTS")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(ResonancePalette.amber)
                        ScientificCitationText(text: blind, knownPdbs: episode.pdbs)
                    }
                    if let fals = dossier.falsificationCriteria, !fals.isEmpty {
                        Divider().overlay(ResonancePalette.border)
                        Text("FALSIFICATION CRITERIA")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(Color.pink)
                        ScientificCitationText(text: fals, knownPdbs: episode.pdbs)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ResonancePalette.background)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.emerald.opacity(0.45), lineWidth: 1))
    }

    private func dossierTabPill(_ index: Int, _ label: String) -> some View {
        let active = selectedTab == index
        return Button {
            selectedTab = index
        } label: {
            Text(label)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? ResonancePalette.emerald : ResonancePalette.background)
                .foregroundStyle(active ? Color.black : Color(white: 0.85))
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(active ? ResonancePalette.emerald : ResonancePalette.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Floating Mini-Player Bar

struct MiniPlayerBar: View {
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var clock: PlaybackClock
    let onTapExpand: () -> Void

    var body: some View {
        if let ep = player.activeEpisode {
            let pct = clock.duration > 0 ? min(1.0, max(0, clock.currentTime / clock.duration)) : 0
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.08))
                        Rectangle()
                            .fill(ResonancePalette.cyan)
                            .frame(width: geo.size.width * pct)
                    }
                }
                .frame(height: 3)

                HStack(spacing: 12) {
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(.black)
                            .frame(width: 38, height: 38)
                            .background(ResonancePalette.cyan)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)

                    Button(action: onTapExpand) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ep.splitTitle.headline)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(TimeFormatter.clock(clock.currentTime)) / \(TimeFormatter.clock(clock.duration)) · \(String(format: "%g×", player.playbackRate))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(ResonancePalette.cyan)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Button {
                        player.skip(by: 30)
                    } label: {
                        Image(systemName: "goforward.30")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
            .background(.ultraThinMaterial)
            .background(ResonancePalette.card)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.cyan.opacity(0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }
}
