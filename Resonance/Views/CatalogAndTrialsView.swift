import SwiftUI

struct CatalogAndTrialsView: View {
    let lockedToClinicalTrials: Bool
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onSelectEpisodeToPlay: (PodcastEpisode, [PodcastEpisode]) -> Void
    let onPlayRandom: () -> Void
    let onOpenSettings: () -> Void

    enum SortMode: String, CaseIterable, Identifiable {
        case standard = "Default Order"
        case newest = "Newest First"
        case shortest = "Shortest First"
        case unplayedFirst = "Unplayed First"
        var id: String { rawValue }
    }

    @State private var hubFilter: String = "all"
    @State private var seriesFilter: EpisodeSeries? = nil
    @State private var sectionFilter: String = "all"
    @State private var trialTierFilter: String = "all"
    @State private var sortMode: SortMode = .standard
    @State private var wrapHubGrid: Bool = false
    @State private var wrapSeriesGrid: Bool = false
    @State private var searchQuery: String = ""
    @State private var dossierSheetEpisode: PodcastEpisode?
    @State private var queuedToastTitle: String?
    @Environment(\.openMolecularViewer) private var openMolecularViewer

    private var effectiveHub: String {
        lockedToClinicalTrials ? "clinical-trials" : hubFilter
    }

    private var selectedChannel: SubjectChannel? {
        catalog.channels.first { $0.slug == effectiveHub }
    }

    private var inProgressStripEpisodes: [PodcastEpisode] {
        let _ = player.progressRevision
        guard !lockedToClinicalTrials,
              effectiveHub == "all",
              seriesFilter == nil,
              searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        let ids = player.inProgressDriveIds.prefix(6)
        guard !ids.isEmpty else { return [] }
        let byId = Dictionary(uniqueKeysWithValues: catalog.episodes.map { ($0.driveId, $0) })
        return ids.compactMap { byId[$0] }
    }

    private var filteredEpisodes: [PodcastEpisode] {
        let _ = player.progressRevision
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hubSet: Set<String>? = selectedChannel.map { Set($0.episodeIds) }

        let matched = catalog.episodes.filter { ep in
            if effectiveHub == "unplayed" {
                if player.isListened(ep.driveId) { return false }
            } else if effectiveHub == "played" {
                if !player.isListened(ep.driveId) { return false }
            } else if effectiveHub == "cinema-video" {
                if !catalog.hasVideo(for: ep) { return false }
            } else if effectiveHub == "cinema-3d" {
                if !catalog.hasCurated3D(for: ep) { return false }
            } else if effectiveHub != "all" {
                let inHub = hubSet?.contains(ep.driveId) ?? ep.hubs.contains(effectiveHub)
                if !inHub { return false }
            }

            if let series = seriesFilter, !catalog.episodeMatchesSeries(ep.driveId, series) {
                return false
            }

            if selectedChannel != nil && sectionFilter != "all" {
                let epSec = ep.hubSectionMap[effectiveHub] ?? ep.trial?.domainPill ?? ""
                if epSec != sectionFilter { return false }
            }

            if effectiveHub == "clinical-trials" && trialTierFilter != "all" {
                let tier = (ep.trial?.tier ?? "").lowercased()
                if trialTierFilter == "phase3" && tier != "phase3" { return false }
                if trialTierFilter == "gems" && tier == "phase3" { return false }
            }

            guard !q.isEmpty else { return true }
            if ep.title.lowercased().contains(q)
                || ep.description.lowercased().contains(q)
                || ep.channelTitle.lowercased().contains(q)
                || (ep.rawTag?.lowercased().contains(q) == true)
                || (ep.primarySeries?.label.lowercased().contains(q) == true)
                || ep.hubSectionMap.values.contains(where: { $0.lowercased().contains(q) }) {
                return true
            }
            if let tr = ep.trial {
                let hay = [tr.compound, tr.codeName, tr.sponsor, tr.target, tr.code]
                    .compactMap { $0?.lowercased() }
                    .joined(separator: " ")
                if hay.contains(q) { return true }
            }
            if ep.pdbs.contains(where: { $0.id.lowercased().contains(q) || ($0.title?.lowercased().contains(q) == true) }) {
                return true
            }
            if ep.sources.contains(where: { $0.title.lowercased().contains(q) || ($0.detail?.lowercased().contains(q) == true) }) {
                return true
            }
            return false
        }

        switch sortMode {
        case .standard:
            guard selectedChannel != nil else { return matched }
            return matched.sorted { a, b in
                let oa = a.hubOrderMap[effectiveHub] ?? 999_999
                let ob = b.hubOrderMap[effectiveHub] ?? 999_999
                if oa != ob { return oa < ob }
                return (a.epNumber ?? 0) > (b.epNumber ?? 0)
            }
        case .newest:
            return matched.sorted { a, b in
                let na = a.epNumber ?? 0
                let nb = b.epNumber ?? 0
                if na != nb { return na > nb }
                return a.title < b.title
            }
        case .shortest:
            return matched.sorted { a, b in
                if a.durationSeconds != b.durationSeconds { return a.durationSeconds < b.durationSeconds }
                return a.title < b.title
            }
        case .unplayedFirst:
            return matched.sorted { a, b in
                let la = player.isListened(a.driveId)
                let lb = player.isListened(b.driveId)
                if la != lb { return !la }
                return (a.epNumber ?? 0) > (b.epNumber ?? 0)
            }
        }
    }

    var body: some View {
        let currentList = filteredEpisodes
        let continueList = inProgressStripEpisodes

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Search Bar + Quick Surprise Me
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search topics, compounds, NCTs, PDBs...", text: $searchQuery)
                            .textFieldStyle(.plain)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                        if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))

                    Button {
                        Haptics.light()
                        onPlayRandom()
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(width: 42, height: 42)
                            .background(ResonancePalette.cyan)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play Random Episode")
                }

                // Queued Feedback Banner
                if let toast = queuedToastTitle {
                    HStack(spacing: 8) {
                        Image(systemName: "text.insert")
                            .foregroundStyle(ResonancePalette.cyan)
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(ResonancePalette.cyan.opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                // Continue Listening Shelf (shows right at top whenever you have half-finished episodes!)
                if !continueList.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("CONTINUE LISTENING")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.secondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(continueList) { ep in
                                    continueListeningCard(ep, in: continueList)
                                }
                            }
                        }
                    }
                }

                // Visual 15-Hub Cover Shelf + Status Filter Chips
                if !lockedToClinicalTrials {
                    let unplayedCount = catalog.episodes.filter { !player.isListened($0.driveId) }.count
                    let playedCount = catalog.episodes.count - unplayedCount
                    let videoCount = catalog.episodes.filter { catalog.hasVideo(for: $0) }.count
                    let hero3dCount = catalog.episodes.filter { catalog.hasCurated3D(for: $0) }.count

                    // Quick Status Filter Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            statusQuickChip("all", "All (\(catalog.episodes.count))")
                            if videoCount > 0 {
                                statusQuickChip("cinema-video", "🎬 1080p Videos (\(videoCount))")
                            }
                            if hero3dCount > 0 {
                                statusQuickChip("cinema-3d", "🧬 Video & 3D (\(hero3dCount))")
                            }
                            statusQuickChip("unplayed", "Unplayed (\(unplayedCount))")
                            statusQuickChip("played", "Listened (\(playedCount))")
                        }
                    }

                    // Subject Hubs Cover Shelf
                    HStack {
                        Text("SUBJECT HUBS (\(catalog.channels.count))")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                wrapHubGrid.toggle()
                            }
                        } label: {
                            Text(wrapHubGrid ? "Compact Row" : "See All \(catalog.channels.count)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.cyan)
                        }
                        .buttonStyle(.plain)
                    }

                    if wrapHubGrid {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(catalog.channels) { ch in
                                visualHubCard(ch, compact: false)
                            }
                        }
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 10) {
                                ForEach(catalog.channels) { ch in
                                    visualHubCard(ch, compact: true)
                                }
                            }
                        }
                    }

                    // Cross-Hub Curated Series & Collections
                    let populatedSeries = catalog.populatedSeries
                    if !populatedSeries.isEmpty {
                        HStack {
                            Text("SERIES & COLLECTIONS")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if seriesFilter != nil {
                                Button {
                                    Haptics.selection()
                                    seriesFilter = nil
                                } label: {
                                    Text("Clear")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(ResonancePalette.amber)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 8)
                            }
                            Button {
                                Haptics.selection()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    wrapSeriesGrid.toggle()
                                }
                            } label: {
                                Text(wrapSeriesGrid ? "Single Row" : "All Series")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.cyan)
                            }
                            .buttonStyle(.plain)
                        }

                        if wrapSeriesGrid {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                seriesFilterButton(nil, "All Series", count: catalog.episodes.count, tintHex: "#06B6D4")
                                ForEach(populatedSeries, id: \.0.id) { item in
                                    seriesFilterButton(item.0, item.0.label, count: item.1, tintHex: item.0.tintHex)
                                }
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 8) {
                                    seriesFilterButton(nil, "All Series", count: catalog.episodes.count, tintHex: "#06B6D4")
                                    ForEach(populatedSeries, id: \.0.id) { item in
                                        seriesFilterButton(item.0, item.0.label, count: item.1, tintHex: item.0.tintHex)
                                    }
                                }
                            }
                        }
                    }
                }

                // Clinical Trials Phase 3 / Phase 1-2 Gems Filter Row
                if effectiveHub == "clinical-trials" {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            tierPill("all", "All Compounds (\(selectedChannel?.episodeCount ?? 91))")
                            tierPill("phase3", "🏆 Phase 3 Marquee")
                            tierPill("gems", "💎 Phase 1/2 Gems")
                        }
                    }
                }

                // Domain / Section Sub-Filter Pills
                if let ch = selectedChannel, ch.sectionCounts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            sectionPill("all", "All Domains (\(ch.episodeCount))")
                            ForEach(ch.sectionCounts) { sc in
                                sectionPill(sc.pill, "\(sc.pill) (\(sc.count))")
                            }
                        }
                    }
                }

                // Results Header + Sort Picker
                HStack(alignment: .center) {
                    Text("\(currentHeadingTitle) · \(currentList.count)")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Menu {
                        ForEach(SortMode.allCases) { mode in
                            Button {
                                Haptics.selection()
                                sortMode = mode
                            } label: {
                                if sortMode == mode {
                                    Label(mode.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(mode.rawValue)
                                }
                            }
                        }
                    } label: {
                        Label(sortMode == .standard ? "Sort" : sortMode.rawValue, systemImage: "arrow.up.arrow.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ResonancePalette.cyan)
                    }
                }

                // Episode Cards
                LazyVStack(spacing: 10) {
                    ForEach(currentList) { ep in
                        episodeCard(ep, in: currentList)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(ResonancePalette.background.ignoresSafeArea())
        .navigationTitle(lockedToClinicalTrials ? "Clinical Trials" : "Browse")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.medium()
                    openMolecularViewer(MolecularViewerTarget(
                        kind: .videoCatalog(tab: .action),
                        driveId: player.activeEpisode?.driveId,
                        epNumber: player.activeEpisode?.epNumber
                    ))
                } label: {
                    Label("Cinema", systemImage: "film.stack")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(hex: "#FB7185"))
                }
                .accessibilityLabel("Open 1080p Molecular Cinema & 3D Studio")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.light()
                    Task { await catalog.refreshCatalog() }
                } label: {
                    if catalog.isSyncing {
                        ProgressView().controlSize(.small).tint(ResonancePalette.cyan)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(ResonancePalette.cyan)
                    }
                }
                .disabled(catalog.isSyncing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.light()
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .refreshable {
            await catalog.refreshCatalog()
        }
        .sheet(item: $dossierSheetEpisode) { ep in
            NavigationStack {
                ScrollView {
                    if let tr = ep.trial {
                        TrialDossierView(episode: ep, dossier: tr)
                            .padding()
                    }
                }
                .background(ResonancePalette.background.ignoresSafeArea())
                .navigationTitle(ep.trial?.compound ?? "Trial Dossier")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dossierSheetEpisode = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
    }

    private var currentHeadingTitle: String {
        if lockedToClinicalTrials {
            return "Clinical Trials Atlas"
        }
        if let series = seriesFilter, let ch = selectedChannel {
            return "\(series.label) · \(ch.label)"
        }
        if let series = seriesFilter {
            return series.label
        }
        if effectiveHub == "unplayed" { return "Unplayed Episodes" }
        if effectiveHub == "played" { return "Listened Episodes" }
        if effectiveHub == "cinema-video" { return "1080p Molecular Videos" }
        if effectiveHub == "cinema-3d" { return "Molecular Video & 3D Heroes" }
        return selectedChannel?.label ?? "All Episodes"
    }

    // MARK: - Subviews

    private func continueListeningCard(_ ep: PodcastEpisode, in list: [PodcastEpisode]) -> some View {
        let accent = Color(hex: ep.accentHex)
        let saved = player.savedPosition(for: ep.driveId)
        let remaining = max(0, ep.durationSeconds - saved)
        let pct = ep.durationSeconds > 0 ? min(1.0, saved / ep.durationSeconds) : 0

        return Button {
            Haptics.light()
            onSelectEpisodeToPlay(ep, list)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    EpisodeCoverArtwork(hubSlug: ep.primaryHub, urlString: ep.coverUrl, accent: accent, size: 46, cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ep.splitTitle.headline)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text("\(TimeFormatter.clock(remaining)) left")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(accent)
                    }
                }
                ProgressView(value: pct)
                    .tint(accent)
            }
            .padding(10)
            .frame(width: 230, alignment: .leading)
            .background(ResonancePalette.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func statusQuickChip(_ slug: String, _ title: String) -> some View {
        let active = effectiveHub == slug
        return Button {
            Haptics.selection()
            hubFilter = slug
            sectionFilter = "all"
            trialTierFilter = "all"
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(active ? ResonancePalette.cyan : ResonancePalette.card)
                .foregroundStyle(active ? .black : .white)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? ResonancePalette.cyan : Color.white.opacity(0.09), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func visualHubCard(_ ch: SubjectChannel, compact: Bool) -> some View {
        let active = effectiveHub == ch.slug
        let accent = Color(hex: ch.accent)

        return Button {
            Haptics.selection()
            if hubFilter == ch.slug {
                hubFilter = "all"
            } else {
                hubFilter = ch.slug
            }
            sectionFilter = "all"
            trialTierFilter = "all"
            if let activeSeries = seriesFilter, hubFilter != "all" {
                let hubSet = Set(ch.episodeIds)
                let hasOverlap = catalog.episodes.contains { ep in
                    hubSet.contains(ep.driveId) && catalog.episodeMatchesSeries(ep.driveId, activeSeries)
                }
                if !hasOverlap {
                    seriesFilter = nil
                }
            }
        } label: {
            Group {
                if compact {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .bottomTrailing) {
                            EpisodeCoverArtwork(hubSlug: ch.slug, urlString: ch.coverUrl, accent: accent, size: 96, cornerRadius: 13)
                            Text("\(ch.episodeCount)")
                                .font(.caption2.monospacedDigit().weight(.heavy))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial)
                                .background(Color.black.opacity(0.55))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                                .padding(5)
                        }
                        Text(ch.label)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(active ? accent : .white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(width: 96, alignment: .leading)
                    }
                    .padding(6)
                    .background(active ? accent.opacity(0.18) : ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(active ? accent : Color.white.opacity(0.07), lineWidth: active ? 1.5 : 1)
                    )
                } else {
                    HStack(spacing: 10) {
                        EpisodeCoverArtwork(hubSlug: ch.slug, urlString: ch.coverUrl, accent: accent, size: 46, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ch.label)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(active ? .black : .white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(ch.episodeCount) eps")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(active ? Color.black.opacity(0.75) : accent)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(active ? accent : ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(active ? accent : Color.white.opacity(0.07), lineWidth: 1)
                    )
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func seriesFilterButton(_ series: EpisodeSeries?, _ title: String, count: Int, tintHex: String) -> some View {
        let active = seriesFilter == series
        let tint = Color(hex: tintHex)
        return Button {
            Haptics.selection()
            if seriesFilter == series && series != nil {
                seriesFilter = nil
            } else {
                seriesFilter = series
                if let picked = series, let ch = selectedChannel {
                    let hubSet = Set(ch.episodeIds)
                    let hasOverlap = catalog.episodes.contains { ep in
                        hubSet.contains(ep.driveId) && catalog.episodeMatchesSeries(ep.driveId, picked)
                    }
                    if !hasOverlap {
                        hubFilter = "all"
                        sectionFilter = "all"
                        trialTierFilter = "all"
                    }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(wrapSeriesGrid ? 3 : 2)
                    .fixedSize(horizontal: !wrapSeriesGrid, vertical: true)
                if wrapSeriesGrid {
                    Spacer(minLength: 0)
                }
                Text("\(count) \(count == 1 ? "ep" : "eps")")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(active ? Color.black.opacity(0.75) : tint)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(
                maxWidth: wrapSeriesGrid ? .infinity : nil,
                maxHeight: wrapSeriesGrid ? .infinity : nil,
                alignment: .topLeading
            )
            .background(active ? tint : tint.opacity(0.10))
            .foregroundStyle(active ? .black : .white)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(active ? tint : tint.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func tierPill(_ id: String, _ label: String) -> some View {
        let active = trialTierFilter == id
        return Button {
            Haptics.selection()
            trialTierFilter = id
        } label: {
            Text(label)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? ResonancePalette.emerald : ResonancePalette.card)
                .foregroundStyle(active ? .black : .white)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func sectionPill(_ pill: String, _ label: String) -> some View {
        let active = sectionFilter == pill
        return Button {
            Haptics.selection()
            sectionFilter = pill
        } label: {
            Text(label)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? ResonancePalette.cyan : ResonancePalette.card)
                .foregroundStyle(active ? .black : Color(white: 0.85))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func episodeCard(_ ep: PodcastEpisode, in list: [PodcastEpisode]) -> some View {
        let accent = Color(hex: ep.accentHex)
        let isCurrent = player.activeEpisode?.driveId == ep.driveId
        let cnt = player.playCount(for: ep.driveId)
        let savedSec = player.savedPosition(for: ep.driveId)
        let split = ep.splitTitle
        let isOff = offline.isSavedOffline(ep.driveId)
        let isFav = player.isFavorite(ep.driveId)

        return VStack(alignment: .leading, spacing: 9) {
            Button {
                Haptics.light()
                onSelectEpisodeToPlay(ep, list)
            } label: {
                HStack(alignment: .top, spacing: 11) {
                    EpisodeCoverArtwork(hubSlug: ep.primaryHub, urlString: ep.coverUrl, accent: accent, size: 50, cornerRadius: 10)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(ep.channelTitle)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                            Text("· \(ep.formattedDuration)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if cnt > 0 {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(ResonancePalette.emerald)
                            }
                        }

                        Text(split.headline)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if let tierLabel = ep.trial?.tierLabel {
                            Text("🧪 \(tierLabel)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.emerald)
                                .lineLimit(1)
                        } else if let series = ep.primarySeries {
                            Text(series.badgeText)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color(hex: series.tintHex))
                                .lineLimit(1)
                        }

                        Text(split.overflow.isEmpty ? ep.description : split.overflow)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(isCurrent ? .black : accent)
                        .frame(width: 34, height: 34)
                        .background(isCurrent ? accent : Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
            }
            .buttonStyle(.plain)

            if savedSec > 5 && cnt == 0 && ep.durationSeconds > 0 {
                let resumePct = min(1.0, savedSec / ep.durationSeconds)
                HStack(spacing: 8) {
                    ProgressView(value: resumePct).tint(accent)
                    Text("\(TimeFormatter.clock(max(0, ep.durationSeconds - savedSec))) left")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(accent)
                }
            }

            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            if cnt > 0 {
                                Haptics.light()
                                player.setPlayCount(0, for: ep.driveId)
                            } else {
                                Haptics.success()
                                player.setPlayCount(1, for: ep.driveId)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: cnt > 0 ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 12, weight: .bold))
                                Text(cnt > 1 ? "\(cnt)×" : (cnt > 0 ? "Listened" : "Mark"))
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(cnt > 0 ? ResonancePalette.emerald.opacity(0.20) : Color.white.opacity(0.06))
                            .foregroundStyle(cnt > 0 ? ResonancePalette.emerald : .secondary)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(cnt > 0 ? ResonancePalette.emerald.opacity(0.50) : Color.white.opacity(0.12), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(cnt > 0 ? "Unmark Listened" : "Mark as Listened")

                        Button {
                            Haptics.light()
                            Task { await offline.toggleOfflineDownload(for: ep) }
                        } label: {
                            if let pct = offline.activeDownloads[ep.driveId] {
                                HStack(spacing: 5) {
                                    DownloadProgressRing(progress: pct, size: 18)
                                    Text("\(Int((pct * 100).rounded()))%")
                                        .font(.caption2.monospacedDigit().weight(.bold))
                                        .foregroundStyle(ResonancePalette.cyan)
                                }
                            } else if isOff {
                                Label("Offline", systemImage: "checkmark.circle.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .lineLimit(1)
                            } else {
                                Label("Download", systemImage: "arrow.down.circle")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .buttonStyle(.plain)

                        Button {
                            Haptics.light()
                            player.toggleFavorite(ep.driveId)
                        } label: {
                            Image(systemName: isFav ? "heart.fill" : "heart")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isFav ? Color.pink : .secondary)
                                .padding(.horizontal, 2)
                        }
                        .buttonStyle(.plain)

                        if ep.trial != nil {
                            Button {
                                Haptics.selection()
                                dossierSheetEpisode = ep
                            } label: {
                                Label("5-Tab Dossier", systemImage: "flask.fill")
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(ResonancePalette.emerald.opacity(0.16))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .buttonStyle(.plain)
                        }

                        if catalog.hasCurated3D(for: ep) {
                            let hasAction = !catalog.actionFilms(for: ep).isEmpty
                            let hasPowers = !catalog.powersOfTen(for: ep).isEmpty
                            let mech = catalog.mechanismRig(for: ep)
                            let topHero = catalog.cinemaHeroes(for: ep).first
                            let badgeText: String = {
                                if hasAction { return "🎬 Video+3D" }
                                if hasPowers { return "🔭 Zoom+3D" }
                                if mech != nil { return "🧪 3D Rig" }
                                return topHero?.isShowcase == true ? "🧱 3D 80nm" : "🧬 3D Hero"
                            }()
                            let badgeTint: Color = {
                                if hasAction { return Color(hex: "#FB7185") }
                                if hasPowers { return ResonancePalette.purple }
                                if mech != nil { return ResonancePalette.amber }
                                return ResonancePalette.cyan
                            }()
                            Button {
                                Haptics.medium()
                                onSelectEpisodeToPlay(ep, list)
                                openMolecularViewer(catalog.defaultMolecularTarget(for: ep))
                            } label: {
                                Text(badgeText)
                                    .font(.caption2.weight(.heavy))
                                    .lineLimit(1)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(badgeTint.opacity(0.18))
                                    .foregroundStyle(badgeTint)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(badgeTint.opacity(0.45), lineWidth: 1))
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }

                Menu {
                    Button {
                        Haptics.light()
                        player.playNext(ep)
                        showQueuedToast("Up Next: \(ep.splitTitle.headline)")
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }

                    Button {
                        Haptics.light()
                        player.addToQueueEnd(ep)
                        showQueuedToast("Added to Queue: \(ep.splitTitle.headline)")
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
                    }

                    if let pid = ep.pairedWith,
                       let companion = catalog.episodes.first(where: { $0.driveId == pid }) {
                        Button {
                            Haptics.light()
                            onSelectEpisodeToPlay(companion, list)
                        } label: {
                            Label("Play Companion Debate", systemImage: "arrow.left.arrow.right")
                        }
                    }

                    Button {
                        player.setPlayCount(cnt > 0 ? 0 : 1, for: ep.driveId)
                    } label: {
                        Label(
                            cnt > 0 ? "Mark as Unplayed" : "Mark as Listened",
                            systemImage: cnt > 0 ? "circle" : "checkmark.circle"
                        )
                    }

                    ShareLink(
                        item: ep.shareURL,
                        subject: Text(split.headline),
                        message: Text("Deep Dive Podcast: “\(split.headline)” (\(ep.channelTitle))")
                    ) {
                        Label("Share Episode", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 24)
                }
            }
        }
        .padding(13)
        .background(isCurrent ? accent.opacity(0.13) : (cnt > 0 ? ResonancePalette.emerald.opacity(0.07) : ResonancePalette.card))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isCurrent ? accent.opacity(0.65) : (cnt > 0 ? ResonancePalette.emerald.opacity(0.32) : Color.white.opacity(0.07)), lineWidth: 1)
        )
    }

    private func showQueuedToast(_ title: String) {
        queuedToastTitle = title
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            await MainActor.run {
                if queuedToastTitle == title {
                    queuedToastTitle = nil
                }
            }
        }
    }
}
