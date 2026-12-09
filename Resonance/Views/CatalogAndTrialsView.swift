import SwiftUI

struct CatalogAndTrialsView: View {
    let lockedToClinicalTrials: Bool
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onSelectEpisodeToPlay: (PodcastEpisode, [PodcastEpisode]) -> Void

    @State private var hubFilter: String = "all"
    @State private var seriesFilter: EpisodeSeries? = nil
    @State private var sectionFilter: String = "all"
    @State private var trialTierFilter: String = "all"
    @State private var wrapHubGrid: Bool = false
    @State private var wrapSeriesGrid: Bool = false
    @State private var searchQuery: String = ""
    @State private var dossierSheetEpisode: PodcastEpisode?

    private var effectiveHub: String {
        lockedToClinicalTrials ? "clinical-trials" : hubFilter
    }

    private var selectedChannel: SubjectChannel? {
        catalog.channels.first { $0.slug == effectiveHub }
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
            } else if effectiveHub != "all" {
                let inHub = hubSet?.contains(ep.driveId) ?? ep.hubs.contains(effectiveHub)
                if !inHub { return false }
            }

            if let series = seriesFilter, !series.matches(ep) {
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

        guard selectedChannel != nil else { return matched }
        return matched.sorted { a, b in
            let oa = a.hubOrderMap[effectiveHub] ?? 999_999
            let ob = b.hubOrderMap[effectiveHub] ?? 999_999
            if oa != ob { return oa < ob }
            return (a.epNumber ?? 0) > (b.epNumber ?? 0)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Heading & Search
                VStack(alignment: .leading, spacing: 6) {
                    let headingTitle: String = {
                        if lockedToClinicalTrials {
                            return "🧪 Clinical Trials Atlas"
                        }
                        if let series = seriesFilter, let ch = selectedChannel {
                            return "\(series.label) · \(ch.label)"
                        }
                        if let series = seriesFilter {
                            return series.label
                        }
                        return selectedChannel?.label ?? "Deep Dive Catalog"
                    }()
                    Text("\(headingTitle) (\(filteredEpisodes.count))")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.white)

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search compounds, NCTs, PDBs, mechanisms...", text: $searchQuery)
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
                    .padding(11)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.border, lineWidth: 1))
                }

                // All 15 Selectable Subject Hub Pills (when in Browse tab)
                if !lockedToClinicalTrials {
                    HStack {
                        Text("SUBJECT HUBS (\(catalog.channels.count))")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            wrapHubGrid.toggle()
                        } label: {
                            Text(wrapHubGrid ? "Single Row ▴" : "All Hubs Grid ▾")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.cyan)
                        }
                        .buttonStyle(.plain)
                    }

                    let unplayedCount = catalog.episodes.filter { !player.isListened($0.driveId) }.count
                    let playedCount = catalog.episodes.count - unplayedCount

                    if wrapHubGrid {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            filterHubButton("all", "All Episodes", count: catalog.episodes.count)
                            filterHubButton("unplayed", "Unplayed", count: unplayedCount)
                            filterHubButton("played", "✓ Listened", count: playedCount)
                            ForEach(catalog.channels) { ch in
                                filterHubButton(ch.slug, ch.label, count: ch.episodeCount)
                            }
                        }
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 8) {
                                filterHubButton("all", "All Episodes", count: catalog.episodes.count)
                                filterHubButton("unplayed", "Unplayed", count: unplayedCount)
                                filterHubButton("played", "✓ Listened", count: playedCount)
                                ForEach(catalog.channels) { ch in
                                    filterHubButton(ch.slug, ch.label, count: ch.episodeCount)
                                }
                            }
                        }
                    }

                    // Cross-Hub Curated Series & Collections (Shoulders of Giants, One Medicine, One Ångström, etc.)
                    let populatedSeries: [(EpisodeSeries, Int)] = EpisodeSeries.allCases.compactMap { s in
                        let c = catalog.episodes.filter { s.matches($0) }.count
                        return c > 0 ? (s, c) : nil
                    }
                    if !populatedSeries.isEmpty {
                        HStack {
                            Text("SERIES & COLLECTIONS (\(populatedSeries.count))")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if seriesFilter != nil {
                                Button {
                                    seriesFilter = nil
                                } label: {
                                    Text("Clear Series ✕")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(ResonancePalette.amber)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 8)
                            }
                            Button {
                                wrapSeriesGrid.toggle()
                            } label: {
                                Text(wrapSeriesGrid ? "Single Row ▴" : "All Series Grid ▾")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.cyan)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)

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

                // Episode Cards
                LazyVStack(spacing: 10) {
                    let currentList = filteredEpisodes
                    ForEach(currentList) { ep in
                        episodeCard(ep, in: currentList)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 90)
        }
        .background(ResonancePalette.background.ignoresSafeArea())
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
        }
    }

    // MARK: - Subviews

    private func filterHubButton(_ slug: String, _ title: String, count: Int) -> some View {
        let active = effectiveHub == slug
        return Button {
            hubFilter = slug
            sectionFilter = "all"
            trialTierFilter = "all"
            // If a series filter is active and doesn't overlap with this newly picked hub, clear it so the user sees the hub's episodes
            if let activeSeries = seriesFilter, slug != "all", slug != "unplayed", slug != "played" {
                let targetChannel = catalog.channels.first { $0.slug == slug }
                let hubSet = targetChannel.map { Set($0.episodeIds) }
                let hasOverlap = catalog.episodes.contains { ep in
                    let inHub = hubSet?.contains(ep.driveId) ?? ep.hubs.contains(slug)
                    return inHub && activeSeries.matches(ep)
                }
                if !hasOverlap {
                    seriesFilter = nil
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption.weight(.bold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(wrapHubGrid ? 3 : 2)
                    .fixedSize(horizontal: !wrapHubGrid, vertical: true)
                if wrapHubGrid {
                    Spacer(minLength: 0)
                }
                Text("\(count) \(count == 1 ? "ep" : "eps")")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(active ? Color.black.opacity(0.75) : ResonancePalette.cyan)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(
                maxWidth: wrapHubGrid ? .infinity : nil,
                maxHeight: wrapHubGrid ? .infinity : nil,
                alignment: .topLeading
            )
            .background(active ? ResonancePalette.cyan : ResonancePalette.card)
            .foregroundStyle(active ? .black : .white)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(active ? ResonancePalette.cyan : ResonancePalette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func seriesFilterButton(_ series: EpisodeSeries?, _ title: String, count: Int, tintHex: String) -> some View {
        let active = seriesFilter == series
        let tint = Color(hex: tintHex)
        return Button {
            if seriesFilter == series && series != nil {
                seriesFilter = nil
            } else {
                seriesFilter = series
                // If the currently selected hub has zero episodes in this series, widen to All Episodes automatically
                if let picked = series, let ch = selectedChannel {
                    let hubSet = Set(ch.episodeIds)
                    let hasOverlap = catalog.episodes.contains { ep in
                        hubSet.contains(ep.driveId) && picked.matches(ep)
                    }
                    if !hasOverlap {
                        hubFilter = "all"
                        sectionFilter = "all"
                        trialTierFilter = "all"
                    }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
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
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(
                maxWidth: wrapSeriesGrid ? .infinity : nil,
                maxHeight: wrapSeriesGrid ? .infinity : nil,
                alignment: .topLeading
            )
            .background(active ? tint : tint.opacity(0.10))
            .foregroundStyle(active ? .black : .white)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(active ? tint : tint.opacity(0.40), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func tierPill(_ id: String, _ label: String) -> some View {
        let active = trialTierFilter == id
        return Button {
            trialTierFilter = id
        } label: {
            Text(label)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? ResonancePalette.emerald : ResonancePalette.card)
                .foregroundStyle(active ? .black : .white)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? ResonancePalette.emerald : ResonancePalette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func sectionPill(_ pill: String, _ label: String) -> some View {
        let active = sectionFilter == pill
        return Button {
            sectionFilter = pill
        } label: {
            Text(label)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(active ? ResonancePalette.cyan : ResonancePalette.card)
                .foregroundStyle(active ? .black : Color(white: 0.85))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? ResonancePalette.cyan : ResonancePalette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func episodeCard(_ ep: PodcastEpisode, in list: [PodcastEpisode]) -> some View {
        let isCurrent = player.activeEpisode?.driveId == ep.driveId
        let cnt = player.playCount(for: ep.driveId)
        let savedSec = player.savedPosition(for: ep.driveId)
        let split = ep.splitTitle
        let isOff = offline.isSavedOffline(ep.driveId)

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                onSelectEpisodeToPlay(ep, list)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(ep.channelTitle)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.cyan)
                                .lineLimit(1)
                            Text("· \(ep.formattedDuration)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if cnt > 0 {
                                Text("✓ \(cnt)×")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(ResonancePalette.emerald.opacity(0.2))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                            }
                        }

                        if let tierLabel = ep.trial?.tierLabel {
                            Text("🧪 \(tierLabel)")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(ResonancePalette.emerald.opacity(0.16))
                                .foregroundStyle(ResonancePalette.emerald)
                                .clipShape(Capsule())
                        } else if let series = ep.primarySeries {
                            let sColor = Color(hex: series.tintHex)
                            Text(series.badgeText)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(sColor.opacity(0.16))
                                .foregroundStyle(sColor)
                                .clipShape(Capsule())
                        }

                        if let paired = ep.pairedTitle, !paired.isEmpty {
                            Text("⚔️ Paired Debate · Companion to “\(paired)”")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.purple)
                                .lineLimit(1)
                        }

                        Text(split.headline)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(split.overflow.isEmpty ? ep.description : split.overflow)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(isCurrent ? .black : ResonancePalette.cyan)
                        .frame(width: 38, height: 38)
                        .background(isCurrent ? ResonancePalette.cyan : ResonancePalette.background)
                        .clipShape(Circle())
                }
            }
            .buttonStyle(.plain)

            if savedSec > 5 && cnt == 0 && ep.durationSeconds > 0 {
                let resumePct = min(1.0, savedSec / ep.durationSeconds)
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: resumePct).tint(ResonancePalette.cyan)
                    Text("Resume at \(TimeFormatter.clock(savedSec))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(ResonancePalette.cyan)
                }
            }

            HStack(spacing: 8) {
                Button {
                    Task { await offline.toggleOfflineDownload(for: ep) }
                } label: {
                    if offline.activeDownloads[ep.driveId] != nil {
                        ProgressView().controlSize(.mini).tint(ResonancePalette.cyan)
                    } else {
                        Text(isOff ? "✓ Downloaded" : "⬇ Offline")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isOff ? ResonancePalette.emerald.opacity(0.2) : ResonancePalette.background)
                            .foregroundStyle(isOff ? ResonancePalette.emerald : ResonancePalette.cyan)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(ResonancePalette.border, lineWidth: 1))
                    }
                }
                .buttonStyle(.plain)

                if ep.trial != nil {
                    Button {
                        dossierSheetEpisode = ep
                    } label: {
                        Text("🧪 4-Tab Dossier")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(ResonancePalette.emerald.opacity(0.16))
                            .foregroundStyle(ResonancePalette.emerald)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(ResonancePalette.emerald.opacity(0.45), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
        }
        .padding(13)
        .background(isCurrent ? ResonancePalette.cyan.opacity(0.12) : ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isCurrent ? ResonancePalette.cyan : (cnt > 0 ? ResonancePalette.emerald.opacity(0.4) : ResonancePalette.border), lineWidth: 1)
        )
    }
}
