import SwiftUI

struct OfflineDownloadsView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onSelectEpisodeToPlay: (PodcastEpisode, [PodcastEpisode]) -> Void
    let onOpenSettings: () -> Void

    @State private var isBatchDownloading: Bool = false
    @State private var confirmClearAll: Bool = false

    private var downloadedEpisodes: [PodcastEpisode] {
        let savedIds = Set(offline.savedEpisodes.keys)
        return catalog.episodes.filter { savedIds.contains($0.driveId) }
    }

    private var playedDownloadedCount: Int {
        let _ = player.progressRevision
        return downloadedEpisodes.filter { player.isListened($0.driveId) && $0.driveId != player.activeEpisode?.driveId }.count
    }

    private var activeDownloadItems: [(PodcastEpisode, Double)] {
        let map = Dictionary(uniqueKeysWithValues: catalog.episodes.map { ($0.driveId, $0) })
        return offline.activeDownloads
            .compactMap { id, pct in map[id].map { ($0, pct) } }
            .sorted { $0.0.title < $1.0.title }
    }

    var body: some View {
        let list = downloadedEpisodes
        let activeItems = activeDownloadItems

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Storage & Commute Pack Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(list.count) \(list.count == 1 ? "Episode" : "Episodes") · \(offline.formattedTotalSize)")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                            Text("Plays instantaneously offline, in airplanes, and on low-signal roads.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    HStack(spacing: 8) {
                        if offline.wifiOnlyDownloads {
                            Label("Wi-Fi Only", systemImage: "wifi")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(ResonancePalette.cyan.opacity(0.16))
                                .foregroundStyle(ResonancePalette.cyan)
                                .clipShape(Capsule())
                        }
                        if player.autoDeletePlayedDownloads {
                            Label("Auto-Delete Played", systemImage: "sparkles")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(ResonancePalette.emerald.opacity(0.16))
                                .foregroundStyle(ResonancePalette.emerald)
                                .clipShape(Capsule())
                        }
                    }

                    Button {
                        Haptics.light()
                        Task { await downloadNextThreeUnplayed() }
                    } label: {
                        HStack {
                            if isBatchDownloading {
                                ProgressView().controlSize(.small).tint(.black)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                            }
                            Text(isBatchDownloading ? "Downloading Commute Pack..." : "Download Next 3 Unplayed")
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(ResonancePalette.cyan)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isBatchDownloading)

                    if playedDownloadedCount > 0 {
                        Button {
                            Haptics.light()
                            offline.removePlayedDownloads(
                                isListened: { player.isListened($0) },
                                excluding: player.activeEpisode?.driveId
                            )
                        } label: {
                            Label("Remove \(playedDownloadedCount) Played \(playedDownloadedCount == 1 ? "Download" : "Downloads")", systemImage: "trash")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(ResonancePalette.amber)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(ResonancePalette.amber.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let notice = offline.lastDownloadNotice {
                        HStack(spacing: 8) {
                            Image(systemName: "wifi.exclamationmark")
                                .foregroundStyle(ResonancePalette.amber)
                            Text(notice)
                                .font(.caption)
                                .foregroundStyle(ResonancePalette.amber)
                            Spacer()
                            Button {
                                offline.lastDownloadNotice = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(ResonancePalette.amber.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(15)
                .background(ResonancePalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )

                // Active In-Flight Downloads
                if !activeItems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("DOWNLOADING (\(activeItems.count))")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(ResonancePalette.cyan)

                        ForEach(activeItems, id: \.0.driveId) { ep, pct in
                            HStack(spacing: 11) {
                                EpisodeCoverArtwork(hubSlug: ep.primaryHub, urlString: ep.coverUrl, accent: Color(hex: ep.accentHex), size: 42, cornerRadius: 9)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ep.splitTitle.headline)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    ProgressView(value: pct)
                                        .tint(ResonancePalette.cyan)
                                    Text("\(Int((pct * 100).rounded()))% downloaded")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    Haptics.light()
                                    offline.cancelDownload(driveId: ep.driveId)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                // Saved Episodes List
                if list.isEmpty && activeItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 32))
                            .foregroundStyle(ResonancePalette.cyan)
                        Text("No Offline Episodes Saved")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Text("Tap “Download Next 3 Unplayed” above or the download icon on any episode to listen anywhere without signal.")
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
                } else if !list.isEmpty {
                    LazyVStack(spacing: 10) {
                        ForEach(list) { ep in
                            let entry = offline.savedEpisodes[ep.driveId]
                            let accent = Color(hex: ep.accentHex)
                            let listened = player.isListened(ep.driveId)

                            HStack(spacing: 11) {
                                Button {
                                    Haptics.light()
                                    onSelectEpisodeToPlay(ep, list)
                                } label: {
                                    HStack(spacing: 11) {
                                        EpisodeCoverArtwork(hubSlug: ep.primaryHub, urlString: ep.coverUrl, accent: accent, size: 48, cornerRadius: 10)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 5) {
                                                Text(ep.channelTitle)
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(accent)
                                                    .lineLimit(1)
                                                if listened {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.caption2)
                                                        .foregroundStyle(ResonancePalette.emerald)
                                                }
                                            }
                                            Text(ep.splitTitle.headline)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Text("\(OfflineStore.formatBytes(entry?.sizeBytes ?? 0)) · \(ep.formattedDuration)")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.light()
                                    offline.removeOfflineDownload(driveId: ep.driveId)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.red.opacity(0.85))
                                        .frame(width: 34, height: 34)
                                        .background(Color.white.opacity(0.06))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(ResonancePalette.background.ignoresSafeArea())
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if !list.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if playedDownloadedCount > 0 {
                            Button {
                                offline.removePlayedDownloads(
                                    isListened: { player.isListened($0) },
                                    excluding: player.activeEpisode?.driveId
                                )
                            } label: {
                                Label("Delete Played Downloads (\(playedDownloadedCount))", systemImage: "checkmark.circle")
                            }
                        }
                        Button(role: .destructive) {
                            confirmClearAll = true
                        } label: {
                            Label("Remove All Downloads", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.white.opacity(0.85))
                    }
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
        .confirmationDialog(
            "Remove all downloaded episodes from this iPhone?",
            isPresented: $confirmClearAll,
            titleVisibility: .visible
        ) {
            Button("Remove All Downloads", role: .destructive) {
                offline.removeAllDownloads(excluding: player.activeEpisode?.driveId)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func downloadNextThreeUnplayed() async {
        isBatchDownloading = true
        defer { isBatchDownloading = false }
        let candidates = catalog.episodes.filter {
            !player.isListened($0.driveId) && !offline.isSavedOffline($0.driveId)
        }.prefix(3)
        for ep in candidates {
            await offline.downloadPermanently(episode: ep)
            if offline.lastDownloadNotice != nil {
                break
            }
        }
    }
}
