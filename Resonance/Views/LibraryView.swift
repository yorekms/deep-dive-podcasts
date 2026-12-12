import SwiftUI

struct LibraryView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onSelectEpisodeToPlay: (PodcastEpisode, [PodcastEpisode]) -> Void
    let onOpenSettings: () -> Void

    enum LibrarySection: String, CaseIterable, Identifiable {
        case inProgress = "In Progress"
        case favorites = "Saved"
        case history = "History"
        var id: String { rawValue }
    }

    @State private var selectedSection: LibrarySection = .inProgress

    private var episodeById: [String: PodcastEpisode] {
        Dictionary(uniqueKeysWithValues: catalog.episodes.map { ($0.driveId, $0) })
    }

    private var inProgressEpisodes: [PodcastEpisode] {
        let _ = player.progressRevision
        let map = episodeById
        return player.inProgressDriveIds.compactMap { map[$0] }
    }

    private var favoriteEpisodes: [PodcastEpisode] {
        catalog.episodes.filter { player.favoriteDriveIds.contains($0.driveId) }
    }

    private var historyEntries: [(ListeningHistoryEntry, PodcastEpisode)] {
        let map = episodeById
        return player.recentHistory.compactMap { entry in
            guard let ep = map[entry.driveId] else { return nil }
            return (entry, ep)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Library Section", selection: $selectedSection) {
                    ForEach(LibrarySection.allCases) { sec in
                        Text(sec.rawValue).tag(sec)
                    }
                }
                .pickerStyle(.segmented)

                switch selectedSection {
                case .inProgress:
                    inProgressSection
                case .favorites:
                    favoritesSection
                case .history:
                    historySection
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(ResonancePalette.background.ignoresSafeArea())
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if selectedSection == .history && !player.recentHistory.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") {
                        Haptics.light()
                        player.clearHistory()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ResonancePalette.amber)
                }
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
    }

    // MARK: - In Progress

    @ViewBuilder
    private var inProgressSection: some View {
        let list = inProgressEpisodes
        if list.isEmpty {
            emptyStateCard(
                icon: "clock.arrow.circlepath",
                title: "No Episodes In Progress",
                message: "Any episode you pause partway through will appear here so you can pick right back up."
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(list) { ep in
                    let saved = player.savedPosition(for: ep.driveId)
                    let remaining = max(0, ep.durationSeconds - saved)
                    let pct = ep.durationSeconds > 0 ? min(1.0, saved / ep.durationSeconds) : 0
                    libraryRow(
                        ep: ep,
                        in: list,
                        subtitle: "\(TimeFormatter.clock(remaining)) left · paused at \(TimeFormatter.clock(saved))",
                        progress: pct,
                        showDismissProgress: true
                    )
                }
            }
        }
    }

    // MARK: - Saved / Favorites

    @ViewBuilder
    private var favoritesSection: some View {
        let list = favoriteEpisodes
        if list.isEmpty {
            emptyStateCard(
                icon: "heart",
                title: "No Saved Episodes Yet",
                message: "Tap the heart on any episode in Now Playing or Browse to build your personal reference list."
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(list) { ep in
                    libraryRow(
                        ep: ep,
                        in: list,
                        subtitle: "\(ep.channelTitle) · \(ep.formattedDuration)",
                        progress: nil,
                        showDismissProgress: false
                    )
                }
            }
        }
    }

    // MARK: - Recently Played History

    @ViewBuilder
    private var historySection: some View {
        let items = historyEntries
        if items.isEmpty {
            emptyStateCard(
                icon: "clock",
                title: "No Listening History Yet",
                message: "Episodes you play will show up here in chronological order so you can always trace back a paper or topic."
            )
        } else {
            let playList = items.map(\.1)
            LazyVStack(spacing: 10) {
                ForEach(items, id: \.0.driveId) { entry, ep in
                    let rel = Self.relativeFormatter.localizedString(for: entry.lastPlayedAt, relativeTo: Date())
                    let playedBadge = player.isListened(ep.driveId) ? " · ✓ Listened" : ""
                    libraryRow(
                        ep: ep,
                        in: playList,
                        subtitle: "\(rel) · \(ep.channelTitle)\(playedBadge)",
                        progress: nil,
                        showDismissProgress: false
                    )
                }
            }
        }
    }

    private func libraryRow(
        ep: PodcastEpisode,
        in list: [PodcastEpisode],
        subtitle: String,
        progress: Double?,
        showDismissProgress: Bool
    ) -> some View {
        let accent = Color(hex: ep.accentHex)
        let isCurrent = player.activeEpisode?.driveId == ep.driveId

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 11) {
                Button {
                    Haptics.light()
                    onSelectEpisodeToPlay(ep, list)
                } label: {
                    HStack(spacing: 11) {
                        EpisodeCoverArtwork(urlString: ep.coverUrl, accent: accent, size: 50, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ep.splitTitle.headline)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(subtitle)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(progress != nil ? ResonancePalette.cyan : .secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)

                Menu {
                    Button {
                        Haptics.light()
                        player.playNext(ep)
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }

                    Button {
                        Haptics.light()
                        player.toggleFavorite(ep.driveId)
                    } label: {
                        Label(
                            player.isFavorite(ep.driveId) ? "Remove from Saved" : "Save Episode",
                            systemImage: player.isFavorite(ep.driveId) ? "heart.slash" : "heart"
                        )
                    }

                    Button {
                        Task { await offline.toggleOfflineDownload(for: ep) }
                    } label: {
                        Label(
                            offline.isSavedOffline(ep.driveId) ? "Remove Download" : "Download Offline",
                            systemImage: offline.isSavedOffline(ep.driveId) ? "trash" : "arrow.down.circle"
                        )
                    }

                    if showDismissProgress {
                        Button {
                            player.setPlayCount(1, for: ep.driveId)
                        } label: {
                            Label("Mark as Listened", systemImage: "checkmark.circle")
                        }
                        Button(role: .destructive) {
                            player.clearInProgress(for: ep.driveId)
                        } label: {
                            Label("Clear Saved Position", systemImage: "xmark.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
            }

            if let pct = progress {
                ProgressView(value: pct)
                    .tint(accent)
            }
        }
        .padding(12)
        .background(isCurrent ? ResonancePalette.cyan.opacity(0.12) : ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(isCurrent ? ResonancePalette.cyan.opacity(0.6) : Color.white.opacity(0.07), lineWidth: 1)
        )
    }

    private func emptyStateCard(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundStyle(ResonancePalette.cyan)
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
}
