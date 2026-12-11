import SwiftUI

struct NowPlayingView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onJumpToBrowse: () -> Void
    let onPlayRandom: () -> Void

    enum StudyDrawer: String, Identifiable {
        case none, dossier, sources, transcript, recap, quiz
        var id: String { rawValue }
    }

    @State private var isOverviewExpanded: Bool = false
    @State private var openDrawer: StudyDrawer = .none
    @State private var transcriptDoc: TranscriptDocument?
    @State private var isLoadingTranscript: Bool = false
    @State private var followTranscript: Bool = true
    @State private var transcriptQuery: String = ""
    @State private var quizSelections: [Int: Int] = [:]

    var body: some View {
        ScrollView {
            if let ep = player.activeEpisode {
                let accent = Color(hex: ep.accentHex)
                let split = ep.splitTitle
                let extraNotes = ep.description.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasExpandable = !split.overflow.isEmpty || split.headline.count > 105 || extraNotes.count > 80

                VStack(alignment: .leading, spacing: 14) {
                    // Quick Navigation Row
                    HStack(spacing: 8) {
                        Button(action: onJumpToBrowse) {
                            Label("Episodes (\(catalog.episodes.count))", systemImage: "list.bullet")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(ResonancePalette.card)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 11))
                                .overlay(RoundedRectangle(cornerRadius: 11).stroke(ResonancePalette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button(action: onPlayRandom) {
                            Label("Random", systemImage: "shuffle")
                                .font(.caption.weight(.heavy))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(ResonancePalette.cyan.opacity(0.18))
                                .foregroundStyle(ResonancePalette.cyan)
                                .clipShape(RoundedRectangle(cornerRadius: 11))
                                .overlay(RoundedRectangle(cornerRadius: 11).stroke(ResonancePalette.cyan.opacity(0.45), lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if let estudiaURL = URL(string: "https://yorekms.github.io/deep-dive-podcasts/estudia/?hub=\(ep.primaryHub)&ep=\(ep.driveId)") {
                            Link(destination: estudiaURL) {
                                Text("🎓 Estudia!")
                                    .font(.caption.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(ResonancePalette.amber.opacity(0.2))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(RoundedRectangle(cornerRadius: 11))
                                    .overlay(RoundedRectangle(cornerRadius: 11).stroke(ResonancePalette.amber.opacity(0.45), lineWidth: 1))
                            }
                        }
                    }

                    // Main Player Card (Transport buttons locked in place; overview expands BELOW controls!)
                    VStack(alignment: .leading, spacing: 12) {
                        // Status & Offline Bar
                        HStack(spacing: 6) {
                            if offline.isSavedOffline(ep.driveId) {
                                Text("✓ Saved Offline")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(ResonancePalette.emerald.opacity(0.2))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                            } else {
                                Text("Native CoreMedia · CarPlay Ready")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(ResonancePalette.cyan.opacity(0.16))
                                    .foregroundStyle(ResonancePalette.cyan)
                                    .clipShape(Capsule())
                            }

                            if player.autoNextEnabled && player.isUpNextPrebuffered {
                                Text("⏭ Next Ready")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(ResonancePalette.emerald.opacity(0.18))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                            }

                            Spacer()

                            Button {
                                Task { await offline.toggleOfflineDownload(for: ep) }
                            } label: {
                                if offline.activeDownloads[ep.driveId] != nil {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(ResonancePalette.cyan)
                                } else {
                                    Label(
                                        offline.isSavedOffline(ep.driveId) ? "Offline ✓" : "Save Offline",
                                        systemImage: offline.isSavedOffline(ep.driveId) ? "checkmark.circle.fill" : "arrow.down.circle"
                                    )
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.background)
                                    .foregroundStyle(offline.isSavedOffline(ep.driveId) ? ResonancePalette.emerald : ResonancePalette.cyan)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.border, lineWidth: 1))
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        // Cover Art + Clamped 2-Line Headline + Teaser
                        HStack(alignment: .top, spacing: 12) {
                            AsyncImage(url: ep.coverUrl.flatMap(URL.init(string:))) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFill()
                                default:
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12).fill(ResonancePalette.cardElevated)
                                        Text("DD").font(.headline.weight(.black)).foregroundStyle(accent)
                                    }
                                }
                            }
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(ep.channelTitle.uppercased())
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(accent)
                                    .lineLimit(1)

                                if let tierLbl = ep.trial?.tierLabel {
                                    Text("🧪 \(tierLbl)")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(ResonancePalette.emerald.opacity(0.18))
                                        .foregroundStyle(ResonancePalette.emerald)
                                        .clipShape(Capsule())
                                } else if let series = ep.primarySeries {
                                    let sColor = Color(hex: series.tintHex)
                                    Text(series.badgeText)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(sColor.opacity(0.18))
                                        .foregroundStyle(sColor)
                                        .clipShape(Capsule())
                                }

                                Text(split.headline)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .onTapGesture {
                                        if hasExpandable { isOverviewExpanded.toggle() }
                                    }

                                if hasExpandable {
                                    HStack(spacing: 8) {
                                        Text(split.overflow.isEmpty ? extraNotes : split.overflow)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Button {
                                            isOverviewExpanded.toggle()
                                        } label: {
                                            Text(isOverviewExpanded ? "Less ▴" : "More ▾")
                                                .font(.caption2.weight(.heavy))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(ResonancePalette.background)
                                                .foregroundStyle(ResonancePalette.cyan)
                                                .clipShape(Capsule())
                                                .overlay(Capsule().stroke(ResonancePalette.border, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        // Resumed Banner
                        if let resumed = player.resumedBannerTime {
                            HStack {
                                Text("Resumed from \(TimeFormatter.clock(resumed))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(ResonancePalette.cyan)
                                Spacer()
                                Button("Start from 0:00") {
                                    player.restartFromBeginning()
                                }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(ResonancePalette.cyan.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        // Isolated Scrubber Slider (ONLY this lightweight row observes PlaybackClock 1×/sec!)
                        PlayerScrubberBar(
                            clock: player.clock,
                            isBuffering: player.isBuffering,
                            accent: accent,
                            onSeek: { player.seek(to: $0) }
                        )

                        // Primary Transport Buttons (Prev, -15s, Play/Pause, +30s, Next)
                        HStack(spacing: 18) {
                            Button {
                                player.playPreviousEpisode()
                            } label: {
                                Image(systemName: "backward.end.fill")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 42)
                                    .background(ResonancePalette.background)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                player.skip(by: -15)
                            } label: {
                                Label("15s", systemImage: "gobackward.15")
                                    .labelStyle(.iconOnly)
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 48, height: 44)
                                    .background(ResonancePalette.background)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Button {
                                player.togglePlayPause()
                            } label: {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 26, weight: .black))
                                    .foregroundStyle(.black)
                                    .frame(width: 62, height: 62)
                                    .background(accent)
                                    .clipShape(Circle())
                                    .shadow(color: accent.opacity(0.4), radius: 10, y: 3)
                            }
                            .buttonStyle(.plain)

                            Button {
                                player.skip(by: 30)
                            } label: {
                                Label("30s", systemImage: "goforward.30")
                                    .labelStyle(.iconOnly)
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 48, height: 44)
                                    .background(ResonancePalette.background)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Button {
                                player.playNextEpisode()
                            } label: {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 42)
                                    .background(ResonancePalette.background)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity)

                        Divider().overlay(ResonancePalette.border)

                        // Speed Selector + Sleep + Auto-Next + Listened Count
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(AudioPlayerEngine.supportedSpeeds, id: \.self) { spd in
                                    let selected = abs(player.playbackRate - spd) < 0.01
                                    Button {
                                        player.playbackRate = spd
                                    } label: {
                                        Text(String(format: "%g×", spd))
                                            .font(.caption.monospacedDigit().weight(.heavy))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 6)
                                            .background(selected ? ResonancePalette.cyan : ResonancePalette.background)
                                            .foregroundStyle(selected ? .black : .white)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            Button {
                                player.autoNextEnabled.toggle()
                            } label: {
                                Text("Auto-Next: \(player.autoNextEnabled ? "On" : "Off")")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(player.autoNextEnabled ? ResonancePalette.cyan.opacity(0.18) : ResonancePalette.background)
                                    .foregroundStyle(player.autoNextEnabled ? ResonancePalette.cyan : .secondary)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(ResonancePalette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Menu {
                                ForEach(AudioPlayerEngine.SleepTimerOption.allCases) { opt in
                                    Button(opt.rawValue) { player.sleepTimer = opt }
                                }
                            } label: {
                                let remText = player.sleepRemainingSeconds.map { " (\(TimeFormatter.clock(Double($0))))" } ?? ""
                                Text("🌙 Sleep: \(player.sleepTimer.rawValue)\(remText)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(ResonancePalette.background)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(ResonancePalette.border, lineWidth: 1))
                            }

                            Spacer()

                            let count = player.playCount(for: ep.driveId)
                            if count > 0 {
                                HStack(spacing: 4) {
                                    Button {
                                        player.setPlayCount(0, for: ep.driveId)
                                    } label: {
                                        Text("✓ \(count)×")
                                            .font(.caption2.weight(.heavy))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 7)
                                            .background(ResonancePalette.emerald.opacity(0.2))
                                            .foregroundStyle(ResonancePalette.emerald)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        player.incrementPlayCount(for: ep.driveId)
                                    } label: {
                                        Text("+1×")
                                            .font(.caption2.monospaced().weight(.heavy))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 7)
                                            .background(ResonancePalette.background)
                                            .foregroundStyle(ResonancePalette.emerald)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(ResonancePalette.border, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else {
                                Button {
                                    player.setPlayCount(1, for: ep.driveId)
                                } label: {
                                    Text("○ Mark Listened")
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 7)
                                        .background(ResonancePalette.background)
                                        .foregroundStyle(.secondary)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(ResonancePalette.border, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Expandable Long Overview Drawer (opens BELOW buttons so controls never move!)
                        if hasExpandable && isOverviewExpanded {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("EPISODE OVERVIEW")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(ResonancePalette.cyan)
                                    Spacer()
                                    Button("Hide ▴") { isOverviewExpanded = false }
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(ResonancePalette.cyan)
                                }
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if !split.overflow.isEmpty {
                                            ScientificCitationText(text: split.overflow, knownPdbs: ep.pdbs)
                                        }
                                        if !extraNotes.isEmpty && extraNotes != split.overflow {
                                            ScientificCitationText(text: extraNotes, knownPdbs: ep.pdbs)
                                        }
                                    }
                                }
                                .frame(maxHeight: 140)
                            }
                            .padding(10)
                            .background(ResonancePalette.background)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))
                        }

                        if let err = player.errorBanner {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(ResonancePalette.amber)
                        }
                    }
                    .padding(15)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(ResonancePalette.border, lineWidth: 1))

                    // Companion Dossier / Sources / Transcript / Recap / Quiz Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            if ep.trial != nil {
                                drawerPill(.dossier, "🧪 Trial Dossier", tint: ResonancePalette.emerald)
                            }
                            if !ep.sources.isEmpty || !ep.pdbs.isEmpty {
                                drawerPill(.sources, "📚 Sources (\(ep.sources.count + ep.pdbs.count))", tint: ResonancePalette.cyan)
                            }
                            drawerPill(.transcript, "💬 Transcript", tint: ResonancePalette.cyan)
                            drawerPill(.recap, "⚡ Recap & Vocab", tint: ResonancePalette.amber)
                            drawerPill(.quiz, "🧠 Quiz", tint: ResonancePalette.purple)
                        }
                    }

                    // Selected Companion Drawer Body
                    switch openDrawer {
                    case .none:
                        if let next = player.upNextEpisode {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("UP NEXT IN QUEUE\(player.isUpNextPrebuffered ? " · PRE-BUFFERED ON IPHONE" : "")")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(player.isUpNextPrebuffered ? ResonancePalette.emerald : ResonancePalette.cyan)
                                    Text(next.splitTitle.headline)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button {
                                    player.playNextEpisode()
                                } label: {
                                    Text("Play Next ⏭")
                                        .font(.caption2.weight(.heavy))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(ResonancePalette.cardElevated)
                                        .foregroundStyle(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(ResonancePalette.border, lineWidth: 1))
                        }

                    case .dossier:
                        if let tr = ep.trial {
                            TrialDossierView(episode: ep, dossier: tr)
                        }

                    case .sources:
                        sourcesAndPdbDrawer(for: ep)

                    case .transcript:
                        transcriptDrawer(for: ep)

                    case .recap:
                        recapAndVocabDrawer(for: ep)

                    case .quiz:
                        quizDrawer()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 28)
                .onChange(of: ep.driveId) { _, newId in
                    isOverviewExpanded = false
                    quizSelections = [:]
                    transcriptDoc = nil
                    if openDrawer == .dossier && ep.trial == nil {
                        openDrawer = .none
                    }
                    if openDrawer == .transcript || openDrawer == .recap || openDrawer == .quiz {
                        Task { await loadTranscriptIfNeeded(driveId: newId) }
                    }
                }
            } else {
                VStack(spacing: 14) {
                    ProgressView().tint(ResonancePalette.cyan)
                    Text(catalog.isSyncing ? "Syncing 15 Deep Dive Subject Hubs..." : "Select an episode to begin listening")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 320)
            }
        }
        .background(ResonancePalette.background.ignoresSafeArea())
    }

    // MARK: - Drawer Subviews

    private func drawerPill(_ target: StudyDrawer, _ title: String, tint: Color) -> some View {
        let active = openDrawer == target
        return Button {
            if active {
                openDrawer = .none
            } else {
                openDrawer = target
                if (target == .transcript || target == .recap || target == .quiz),
                   let id = player.activeEpisode?.driveId {
                    Task { await loadTranscriptIfNeeded(driveId: id) }
                }
            }
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(active ? tint : ResonancePalette.card)
                .foregroundStyle(active ? .black : .white)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? tint : tint.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func loadTranscriptIfNeeded(driveId: String) async {
        guard transcriptDoc?.driveId != driveId else { return }
        isLoadingTranscript = true
        let doc = await catalog.fetchTranscript(for: driveId)
        transcriptDoc = doc
        isLoadingTranscript = false
    }

    private func sourcesAndPdbDrawer(for ep: PodcastEpisode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !ep.pdbs.isEmpty {
                Text("🔬 1-ÅNGSTRÖM RCSB PDB STRUCTURES (\(ep.pdbs.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.cyan)

                ForEach(ep.pdbs) { p in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("PDB \(p.id)")
                                .font(.caption.monospaced().weight(.black))
                                .foregroundStyle(ResonancePalette.cyan)
                            Spacer()
                            let meta = [p.method, p.res].compactMap { $0 }.joined(separator: " · ")
                            if !meta.isEmpty {
                                Text(meta)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let t = p.title, !t.isEmpty {
                            Text(t).font(.caption).foregroundStyle(.white)
                        }
                        HStack(spacing: 8) {
                            if let u = p.rcsbEntryURL {
                                Link("RCSB Entry ↗", destination: u)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.cyan)
                            }
                            if let m = p.molStar3DURL {
                                Link("3D Mol* Viewer ↗", destination: m)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.emerald)
                            }
                            if let paper = p.paperURL {
                                Link("Structure Paper ↗", destination: paper)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.amber)
                            }
                        }
                    }
                    .padding(10)
                    .background(ResonancePalette.background)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }

            if !ep.sources.isEmpty {
                Text("📖 PRIMARY LITERATURE & REGISTRIES (\(ep.sources.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.amber)

                ForEach(ep.sources) { src in
                    VStack(alignment: .leading, spacing: 5) {
                        if let uStr = src.url, let u = URL(string: uStr) {
                            Link(destination: u) {
                                Text("\(src.title) ↗")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.leading)
                            }
                        } else {
                            Text(src.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        if let det = src.detail, !det.isEmpty {
                            ScientificCitationText(text: det, knownPdbs: ep.pdbs)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ResonancePalette.background)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.border, lineWidth: 1))
    }

    private func transcriptDrawer(for ep: PodcastEpisode) -> some View {
        let turns = (transcriptDoc?.transcript ?? []).filter {
            transcriptQuery.trimmingCharacters(in: .whitespaces).isEmpty
                || $0.text.localizedCaseInsensitiveContains(transcriptQuery)
                || $0.speaker.localizedCaseInsensitiveContains(transcriptQuery)
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SYNCHRONIZED TRANSCRIPT")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.cyan)
                Spacer()
                Button {
                    followTranscript.toggle()
                } label: {
                    Text(followTranscript ? "Follow: On" : "Follow: Off")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(followTranscript ? ResonancePalette.cyan.opacity(0.2) : ResonancePalette.background)
                        .foregroundStyle(followTranscript ? ResonancePalette.cyan : .secondary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            TextField("Search dialogue...", text: $transcriptQuery)
                .textFieldStyle(.plain)
                .font(.caption)
                .padding(8)
                .background(ResonancePalette.background)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 9))

            if isLoadingTranscript {
                ProgressView("Loading synchronized transcript...")
                    .font(.caption)
                    .tint(ResonancePalette.cyan)
                    .padding(.vertical, 20)
            } else if turns.isEmpty {
                ScientificCitationText(text: ep.description, knownPdbs: ep.pdbs)
            } else {
                SynchronizedTranscriptList(
                    turns: turns,
                    clock: player.clock,
                    followTranscript: followTranscript,
                    onJumpToTime: { startSec in
                        player.seek(to: startSec)
                        if !player.isPlaying { player.play() }
                    }
                )
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.border, lineWidth: 1))
    }

    private func recapAndVocabDrawer(for ep: PodcastEpisode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if isLoadingTranscript {
                ProgressView("Loading study recap...").tint(ResonancePalette.amber)
            } else if let kit = transcriptDoc?.teenKit {
                if let tldr = kit.tldr, !tldr.isEmpty {
                    Text("BIG PICTURE SUMMARY")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.cyan)
                    Text(tldr).font(.footnote.weight(.medium)).foregroundStyle(.white)
                }
                if let why = kit.whyItMatters, !why.isEmpty {
                    Text("Why it matters: \(why)")
                        .font(.caption)
                        .foregroundStyle(ResonancePalette.amber)
                }
                if let takeaways = kit.keyTakeaways, !takeaways.isEmpty {
                    Text("KEY TAKEAWAYS")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.emerald)
                    ForEach(Array(takeaways.enumerated()), id: \.offset) { idx, item in
                        Text("\(idx + 1). \(item)")
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                }
                if let vocab = kit.vocab, !vocab.isEmpty {
                    Text("KEY TERMS")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.amber)
                    ForEach(vocab) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.term).font(.caption.weight(.bold)).foregroundStyle(ResonancePalette.amber)
                            Text(v.meaning).font(.caption).foregroundStyle(Color(white: 0.86))
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ResonancePalette.background)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                }
            } else {
                ScientificCitationText(text: ep.description, knownPdbs: ep.pdbs)
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.border, lineWidth: 1))
    }

    private func quizDrawer() -> some View {
        let questions = transcriptDoc?.teenKit?.quiz ?? []
        return VStack(alignment: .leading, spacing: 12) {
            Text("BRAIN CHECK QUIZ")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(ResonancePalette.purple)

            if isLoadingTranscript {
                ProgressView("Loading quiz...").tint(ResonancePalette.purple)
            } else if questions.isEmpty {
                Text("No quiz items attached to this episode yet — tap 🎓 Estudia! above for the 7,600+ Q&A flashcard deck.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(questions.enumerated()), id: \.offset) { qIdx, q in
                    let picked = quizSelections[qIdx]
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Q\(qIdx + 1). \(q.question)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)

                        ForEach(Array(q.options.enumerated()), id: \.offset) { oIdx, opt in
                            let isCorrect = oIdx == q.correctIndex
                            let isPicked = picked == oIdx
                            Button {
                                quizSelections[qIdx] = oIdx
                            } label: {
                                Text(opt)
                                    .font(.caption)
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        picked == nil
                                            ? ResonancePalette.background
                                            : (isCorrect ? ResonancePalette.emerald.opacity(0.22) : (isPicked ? Color.red.opacity(0.22) : ResonancePalette.background))
                                    )
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9).stroke(
                                            picked != nil && isCorrect ? ResonancePalette.emerald : ResonancePalette.border,
                                            lineWidth: 1
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        if let picked, let exp = q.explanation, !exp.isEmpty {
                            Text("\(picked == q.correctIndex ? "✓ Correct — " : "💡 Note — ")\(exp)")
                                .font(.caption2)
                                .foregroundStyle(picked == q.correctIndex ? ResonancePalette.emerald : ResonancePalette.amber)
                        }
                    }
                    .padding(10)
                    .background(ResonancePalette.cardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.border, lineWidth: 1))
    }
}

// MARK: - Isolated Clock-Observing Subviews (Zero Full-Screen Redraws Per Second!)

private struct PlayerScrubberBar: View {
    @ObservedObject var clock: PlaybackClock
    let isBuffering: Bool
    let accent: Color
    let onSeek: (Double) -> Void

    @State private var isScrubbing: Bool = false
    @State private var scrubSeconds: Double = 0

    var body: some View {
        let shownTime = isScrubbing ? scrubSeconds : clock.currentTime
        let total = max(60, clock.duration)
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { shownTime },
                    set: { newVal in
                        isScrubbing = true
                        scrubSeconds = newVal
                    }
                ),
                in: 0...total,
                onEditingChanged: { editing in
                    if !editing {
                        onSeek(scrubSeconds)
                        isScrubbing = false
                    }
                }
            )
            .tint(accent)

            HStack {
                Text(TimeFormatter.clock(shownTime))
                Spacer()
                if isBuffering {
                    Text("Buffering...")
                        .foregroundStyle(ResonancePalette.cyan)
                }
                Spacer()
                Text("-\(TimeFormatter.clock(max(0, total - shownTime)))")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

private struct SynchronizedTranscriptList: View {
    let turns: [TranscriptTurn]
    @ObservedObject var clock: PlaybackClock
    let followTranscript: Bool
    let onJumpToTime: (Double) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(turns) { turn in
                        let active = clock.currentTime >= turn.startTime && clock.currentTime < turn.endTime
                        Button {
                            onJumpToTime(turn.startTime)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(turn.speaker)
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(active ? ResonancePalette.cyan : ResonancePalette.amber)
                                    Spacer()
                                    Text(TimeFormatter.clock(turn.startTime))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Text(turn.text)
                                    .font(.footnote)
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(active ? ResonancePalette.cyan.opacity(0.16) : ResonancePalette.background)
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11)
                                    .stroke(active ? ResonancePalette.cyan : ResonancePalette.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(turn.id)
                    }
                }
            }
            .frame(height: 360)
            .onChange(of: Int(clock.currentTime / 3)) { _, _ in
                guard followTranscript,
                      let activeTurn = turns.first(where: { clock.currentTime >= $0.startTime && clock.currentTime < $0.endTime }) else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(activeTurn.id, anchor: .center)
                }
            }
        }
    }
}
