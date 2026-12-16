import SwiftUI
import UIKit

struct LibraryView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onSelectEpisodeToPlay: (PodcastEpisode, [PodcastEpisode]) -> Void
    let onJumpToMoment: (AudioMoment) -> Void
    let onOpenSettings: () -> Void

    enum LibrarySection: String, CaseIterable, Identifiable {
        case inProgress = "In Progress"
        case favorites = "Saved"
        case moments = "Moments"
        case history = "History"
        var id: String { rawValue }
    }

    @State private var selectedSection: LibrarySection = .inProgress
    @State private var editingMoment: AudioMoment?
    @State private var copiedMomentId: UUID?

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
                case .moments:
                    momentsSection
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
        .sheet(item: $editingMoment) { moment in
            MomentNoteSheet(moment: moment) { newNote in
                player.updateMomentNote(id: moment.id, note: newNote)
            }
            .presentationDetents([.medium])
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

    // MARK: - Timestamped Moments / Highlights

    @ViewBuilder
    private var momentsSection: some View {
        let moments = player.savedMoments
        let map = episodeById
        if moments.isEmpty {
            emptyStateCard(
                icon: "bookmark.fill",
                title: "No Saved Moments Yet",
                message: "Tap “Save Moment” in Now Playing or the bookmark icon on any transcript line to capture timestamped quotes and notes."
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(moments) { m in
                    let ep = map[m.driveId]
                    let accent = Color(hex: ep?.accentHex ?? "#F59E0B")
                    let exportText = m.formattedExportText(shareURL: ep?.shareURL)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 10) {
                            Button {
                                Haptics.light()
                                onJumpToMoment(m)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Label(m.formattedTimestamp, systemImage: "play.fill")
                                            .font(.caption2.monospacedDigit().weight(.heavy))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(ResonancePalette.amber.opacity(0.2))
                                            .foregroundStyle(ResonancePalette.amber)
                                            .clipShape(Capsule())
                                        Text(m.channelTitle)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(accent)
                                            .lineLimit(1)
                                    }
                                    Text(m.episodeTitle)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }

                        if let excerpt = m.excerpt, !excerpt.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                if let spk = m.speaker, !spk.isEmpty {
                                    Text(spk.uppercased())
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(ResonancePalette.cyan)
                                }
                                Text("“\(excerpt)”")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ResonancePalette.background)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        if let note = m.note, !note.isEmpty {
                            Text("Note: \(note)")
                                .font(.caption)
                                .foregroundStyle(ResonancePalette.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 14) {
                            Button {
                                editingMoment = m
                            } label: {
                                Label(m.note == nil ? "Add Note" : "Edit Note", systemImage: "square.and.pencil")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                UIPasteboard.general.string = exportText
                                Haptics.success()
                                copiedMomentId = m.id
                                Task {
                                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                                    await MainActor.run {
                                        if copiedMomentId == m.id { copiedMomentId = nil }
                                    }
                                }
                            } label: {
                                Label(copiedMomentId == m.id ? "Copied" : "Copy", systemImage: copiedMomentId == m.id ? "checkmark" : "doc.on.doc")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(copiedMomentId == m.id ? ResonancePalette.emerald : .secondary)
                            }
                            .buttonStyle(.plain)

                            ShareLink(item: exportText) {
                                Label("Share", systemImage: "square.and.arrow.up")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                Haptics.light()
                                player.deleteMoment(id: m.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(ResonancePalette.amber.opacity(0.25), lineWidth: 1)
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
        let _ = player.progressRevision
        let accent = Color(hex: ep.accentHex)
        let isCurrent = player.activeEpisode?.driveId == ep.driveId
        let isListened = player.isListened(ep.driveId)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 11) {
                Button {
                    Haptics.light()
                    onSelectEpisodeToPlay(ep, list)
                } label: {
                    HStack(spacing: 11) {
                        EpisodeCoverArtwork(hubSlug: ep.primaryHub, urlString: ep.coverUrl, accent: accent, size: 50, cornerRadius: 10)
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

                Button {
                    if isListened {
                        Haptics.light()
                        player.setPlayCount(0, for: ep.driveId)
                    } else {
                        Haptics.success()
                        player.setPlayCount(1, for: ep.driveId)
                    }
                } label: {
                    Image(systemName: isListened ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isListened ? ResonancePalette.emerald : .secondary)
                        .frame(width: 30, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isListened ? "Mark as Unplayed" : "Mark as Listened")

                Menu {
                    Button {
                        Haptics.light()
                        player.playNext(ep)
                    } label: {
                        Label("Play Next", systemImage: "text.insert")
                    }

                    Button {
                        Haptics.light()
                        player.addToQueueEnd(ep)
                    } label: {
                        Label("Add to Queue", systemImage: "text.append")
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

                    if isListened {
                        Button {
                            player.setPlayCount(0, for: ep.driveId)
                        } label: {
                            Label("Mark as Unplayed", systemImage: "circle")
                        }
                    } else {
                        Button {
                            player.setPlayCount(1, for: ep.driveId)
                        } label: {
                            Label("Mark as Listened", systemImage: "checkmark.circle")
                        }
                    }

                    if showDismissProgress {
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
        .background(isCurrent ? ResonancePalette.cyan.opacity(0.12) : (isListened ? ResonancePalette.emerald.opacity(0.06) : ResonancePalette.card))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(isCurrent ? ResonancePalette.cyan.opacity(0.6) : (isListened ? ResonancePalette.emerald.opacity(0.28) : Color.white.opacity(0.07)), lineWidth: 1)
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
