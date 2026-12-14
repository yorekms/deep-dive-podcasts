import AVKit
import SafariServices
import SwiftUI
import UIKit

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

// MARK: - Subtle iOS Haptics & SF Symbol Helpers

@MainActor
enum Haptics {
    static func light() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
    }

    static func medium() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
    }

    static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.selectionChanged()
    }

    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
    }
}

enum SkipSymbol {
    static func backward(_ seconds: Int) -> String {
        switch seconds {
        case 10: return "gobackward.10"
        case 30: return "gobackward.30"
        case 45: return "gobackward.45"
        case 60: return "gobackward.60"
        default: return "gobackward.15"
        }
    }

    static func forward(_ seconds: Int) -> String {
        switch seconds {
        case 10: return "goforward.10"
        case 15: return "goforward.15"
        case 45: return "goforward.45"
        case 60: return "goforward.60"
        default: return "goforward.30"
        }
    }
}

// MARK: - Native AirPlay / Bluetooth Speaker Output Picker

struct AirPlayRoutePickerButton: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = UIColor(ResonancePalette.cyan)

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.backgroundColor = .clear
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
    }
}

// MARK: - In-App Safari Sheet (Keeps Audio Rolling While Viewing PubMed, PDB, NCT & Estudia)

struct IdentifiableURL: Identifiable, Hashable {
    let id = UUID()
    let url: URL
}

struct InAppSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let cfg = SFSafariViewController.Configuration()
        cfg.entersReaderIfAvailable = false
        cfg.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: url, configuration: cfg)
        vc.preferredBarTintColor = UIColor(ResonancePalette.background)
        vc.preferredControlTintColor = UIColor(ResonancePalette.cyan)
        vc.dismissButtonStyle = .done
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - Reusable Artwork Thumbnail & Circular Download Progress Ring

struct EpisodeCoverArtwork: View {
    var hubSlug: String? = nil
    let urlString: String?
    let accent: Color
    var size: CGFloat = 52
    var cornerRadius: CGFloat = 11

    var body: some View {
        Group {
            if let slug = hubSlug, let localImg = UIImage(named: "hub-cover-\(slug)") {
                Image(uiImage: localImg)
                    .resizable()
                    .scaledToFill()
            } else {
                AsyncImage(url: urlString.flatMap(URL.init(string:))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        ZStack {
                            LinearGradient(
                                colors: [accent.opacity(0.32), ResonancePalette.cardElevated],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "waveform")
                                .font(.system(size: max(14, size * 0.34), weight: .bold))
                                .foregroundStyle(accent)
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
    }
}

struct DownloadProgressRing: View {
    let progress: Double
    var size: CGFloat = 24
    var tint: Color = ResonancePalette.cyan

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.22), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.04, min(1.0, progress))))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            RoundedRectangle(cornerRadius: 1.5)
                .fill(tint)
                .frame(width: size * 0.28, height: size * 0.28)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Native Wrapping FlowLayout (Zero Hidden Horizontal-Scroll Pills)

struct FlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if currentX > 0 && currentX + size.width > maxWidth {
                maxRowWidth = max(maxRowWidth, currentX - horizontalSpacing)
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        maxRowWidth = max(maxRowWidth, max(0, currentX - horizontalSpacing))
        return CGSize(
            width: maxWidth.isFinite ? maxWidth : maxRowWidth,
            height: currentY + rowHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > bounds.minX && (x - bounds.minX) + size.width > maxWidth {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            view.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: min(size.width, maxWidth), height: size.height)
            )
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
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

        // 2. Explicit PDB codes (e.g., PDB 8HUO) + episode's known PDBs mentioned in text -> opens live 3D Molecular Stage
        if let re = Self.rePDB {
            for m in re.matches(in: text, range: fullRange) where m.numberOfRanges > 1 {
                let pdb = ns.substring(with: m.range(at: 1)).uppercased()
                appendUnique("🧬 PDB \(pdb)", "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(pdb)", "cyan")
            }
        }
        for p in knownPdbs where !p.id.isEmpty && text.localizedCaseInsensitiveContains(p.id) {
            appendUnique("🧬 PDB \(p.id)", "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(p.id)", "cyan")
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
                FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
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

    private func chipColor(_ name: String) -> Color {
        switch name {
        case "emerald": return ResonancePalette.emerald
        case "amber": return ResonancePalette.amber
        default: return ResonancePalette.cyan
        }
    }
}

// MARK: - Reusable 5-Tab Clinical Trial Dossier Card

struct TrialDossierView: View {
    let episode: PodcastEpisode
    let dossier: TrialDossier
    @State private var selectedTab: Int = 0

    private func wartsTint(for level: String?) -> Color {
        switch (level ?? "").lowercased() {
        case "retracted-withdrawn": return Color.red
        case "major-wart": return Color.orange
        case "caution": return ResonancePalette.amber
        default: return ResonancePalette.cyan
        }
    }

    var body: some View {
        let hasWarts = dossier.forensicWarts != nil
        let wTint = wartsTint(for: dossier.forensicWarts?.alertLevel)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CLINICAL TRIAL DOSSIER · \(dossier.code ?? "ATLAS")")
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
                            .background(ResonancePalette.emerald.opacity(0.18))
                            .foregroundStyle(ResonancePalette.emerald)
                            .clipShape(Capsule())
                    }
                }
            }

            if let warts = dossier.forensicWarts, let badge = warts.badgeLabel, !badge.isEmpty {
                Button {
                    Haptics.selection()
                    selectedTab = 4
                } label: {
                    HStack(spacing: 6) {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(wTint)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(wTint)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(wTint.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(wTint.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                dossierTabPill(0, "1. Compound & PDB Logic")
                dossierTabPill(1, "2. Predecessor Graveyard")
                dossierTabPill(2, "3. Comparator Audit")
                dossierTabPill(3, "4. Stipulations & Falsification")
                if hasWarts {
                    dossierTabPill(4, "5. Warts & Retractions", tint: wTint)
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
                case 3:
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
                default:
                    if let warts = dossier.forensicWarts {
                        if let rec = warts.retractionAndRegulatoryRecord, !rec.isEmpty {
                            Text("RETRACTION & REGULATORY RECORD")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(wTint)
                            ScientificCitationText(text: rec, knownPdbs: episode.pdbs)
                        }
                        if let mistakes = warts.scientificAndProtocolMistakes, !mistakes.isEmpty {
                            Divider().overlay(ResonancePalette.border)
                            Text("SCIENTIFIC & PROTOCOL MISTAKES")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(ResonancePalette.amber)
                            ScientificCitationText(text: mistakes, knownPdbs: episode.pdbs)
                        }
                        if let safety = warts.drugSafetyAndPatientWarts, !safety.isEmpty {
                            Divider().overlay(ResonancePalette.border)
                            Text("DRUG SAFETY & PATIENT WARTS")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(Color.pink)
                            ScientificCitationText(text: safety, knownPdbs: episode.pdbs)
                        }
                    } else {
                        Text("No forensic warts or retractions logged for this trial.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.emerald.opacity(0.35), lineWidth: 1))
        .onChange(of: episode.driveId) { _, _ in
            selectedTab = 0
        }
    }

    private func dossierTabPill(_ index: Int, _ label: String, tint: Color = ResonancePalette.emerald) -> some View {
        let active = selectedTab == index
        return Button {
            Haptics.selection()
            selectedTab = index
        } label: {
            Text(label)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? tint : ResonancePalette.background)
                .foregroundStyle(active ? Color.black : Color(white: 0.85))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Timestamped Moment Note Editor Sheet

struct MomentNoteSheet: View {
    let moment: AudioMoment
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var noteText: String

    init(moment: AudioMoment, onSave: @escaping (String) -> Void) {
        self.moment = moment
        self.onSave = onSave
        self._noteText = State(initialValue: moment.note ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(moment.episodeTitle) · \(moment.formattedTimestamp)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ResonancePalette.cyan)
                        .lineLimit(2)
                    if let excerpt = moment.excerpt, !excerpt.isEmpty {
                        Text("“\(excerpt)”")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(4)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ResonancePalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12))

                Text("YOUR NOTE")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.secondary)

                TextEditor(text: $noteText)
                    .scrollContentBackground(.hidden)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(minHeight: 110)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))

                Spacer()
            }
            .padding(16)
            .background(ResonancePalette.background.ignoresSafeArea())
            .navigationTitle("Moment Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        Haptics.success()
                        onSave(noteText)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(ResonancePalette.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Floating Mini-Player Bar

struct MiniPlayerBar: View {
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var clock: PlaybackClock
    let onTapExpand: () -> Void

    var body: some View {
        if let ep = player.activeEpisode {
            let accent = Color(hex: ep.accentHex)
            let pct = clock.duration > 0 ? min(1.0, max(0, clock.currentTime / clock.duration)) : 0
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.08))
                        Rectangle()
                            .fill(accent)
                            .frame(width: geo.size.width * pct)
                    }
                }
                .frame(height: 2.5)

                HStack(spacing: 11) {
                    Button(action: onTapExpand) {
                        HStack(spacing: 10) {
                            EpisodeCoverArtwork(hubSlug: ep.primaryHub, urlString: ep.coverUrl, accent: accent, size: 40, cornerRadius: 9)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ep.splitTitle.headline)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("\(ep.channelTitle) · \(TimeFormatter.clock(max(0, clock.duration - clock.currentTime))) left")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.light()
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.10))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.light()
                        player.skip(by: Double(player.skipForwardSeconds))
                    } label: {
                        Image(systemName: SkipSymbol.forward(player.skipForwardSeconds))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(.ultraThinMaterial)
            .background(ResonancePalette.card.opacity(0.92))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.5), radius: 14, y: 5)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }
}
