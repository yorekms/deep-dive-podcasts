import SwiftUI

struct OfflineDownloadsView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onSelectEpisodeToPlay: (PodcastEpisode, [PodcastEpisode]) -> Void

    @State private var isBatchDownloading: Bool = false

    private var downloadedEpisodes: [PodcastEpisode] {
        let savedIds = Set(offline.savedEpisodes.keys)
        return catalog.episodes.filter { savedIds.contains($0.driveId) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Storage & Commute Batch Pack Header
                VStack(alignment: .leading, spacing: 8) {
                    Text("AIRPLANE & CAR-COMMUTE READY")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.emerald)

                    Text("Offline Episodes (\(downloadedEpisodes.count))")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.white)

                    Text("\(offline.formattedTotalSize) stored on iPhone — plays in 0.0s with zero cellular signal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        Task { await downloadNextThreeUnplayed() }
                    } label: {
                        HStack {
                            if isBatchDownloading {
                                ProgressView().controlSize(.small).tint(.black)
                            } else {
                                Image(systemName: "car.fill")
                            }
                            Text(isBatchDownloading ? "Downloading Commute Pack..." : "Download Next 3 Unplayed for Commute")
                                .font(.caption.weight(.heavy))
                        }
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(ResonancePalette.cyan)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(isBatchDownloading)
                }
                .padding(15)
                .background(ResonancePalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.emerald.opacity(0.45), lineWidth: 1))

                if downloadedEpisodes.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle")
                            .font(.largeTitle)
                            .foregroundStyle(ResonancePalette.cyan)
                        Text("No offline episodes saved yet")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                        Text("Tap “Download Next 3 Unplayed for Commute” above or “⬇ Offline” on any podcast for zero-buffering playback anywhere.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    let list = downloadedEpisodes
                    ForEach(list) { ep in
                        let entry = offline.savedEpisodes[ep.driveId]
                        HStack(spacing: 12) {
                            Button {
                                onSelectEpisodeToPlay(ep, list)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ep.channelTitle)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(ResonancePalette.cyan)
                                    Text(ep.splitTitle.headline)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text("\(OfflineStore.formatBytes(entry?.sizeBytes ?? 0)) · \(ep.formattedDuration)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(ResonancePalette.emerald)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            Button {
                                offline.removeOfflineDownload(driveId: ep.driveId)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.red)
                                    .frame(width: 34, height: 34)
                                    .background(ResonancePalette.background)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(13)
                        .background(ResonancePalette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(ResonancePalette.border, lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 90)
        }
        .background(ResonancePalette.background.ignoresSafeArea())
    }

    private func downloadNextThreeUnplayed() async {
        isBatchDownloading = true
        defer { isBatchDownloading = false }
        let candidates = catalog.episodes.filter {
            !player.isListened($0.driveId) && !offline.isSavedOffline($0.driveId)
        }.prefix(3)
        for ep in candidates {
            await offline.downloadPermanently(episode: ep)
        }
    }
}
