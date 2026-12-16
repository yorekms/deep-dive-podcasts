import SwiftUI

struct QueueSheetView: View {
    @ObservedObject var player: AudioPlayerEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Section 1: Now Playing
                if let active = player.activeEpisode {
                    Section {
                        HStack(spacing: 12) {
                            EpisodeCoverArtwork(
                                hubSlug: active.primaryHub,
                                urlString: active.coverUrl,
                                accent: Color(hex: active.accentHex),
                                size: 46,
                                cornerRadius: 10
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(active.splitTitle.headline)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text("\(active.channelTitle) · \(active.formattedDuration)")
                                    .font(.caption2)
                                    .foregroundStyle(Color(hex: active.accentHex))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                Haptics.light()
                                player.togglePlayPause()
                            } label: {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(width: 34, height: 34)
                                    .background(Color(hex: active.accentHex))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(ResonancePalette.card)
                    } header: {
                        Text("Now Playing")
                    }
                }

                // Section 2: User's Custom Queue (Drag to Reorder + Swipe to Delete)
                Section {
                    if player.manualQueue.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your custom queue is empty")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Tap ⋯ on any episode in Browse or Library and choose “Play Next” or “Add to Queue” to build your lineup.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                        .listRowBackground(ResonancePalette.card)
                    } else {
                        ForEach(player.manualQueue) { ep in
                            Button {
                                Haptics.light()
                                player.jumpToQueuedEpisode(ep)
                                dismiss()
                            } label: {
                                HStack(spacing: 11) {
                                    EpisodeCoverArtwork(
                                        hubSlug: ep.primaryHub,
                                        urlString: ep.coverUrl,
                                        accent: Color(hex: ep.accentHex),
                                        size: 42,
                                        cornerRadius: 9
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ep.splitTitle.headline)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text("\(ep.channelTitle) · \(ep.formattedDuration)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(ResonancePalette.card)
                        }
                        .onMove { source, destination in
                            Haptics.selection()
                            player.moveInManualQueue(from: source, to: destination)
                        }
                        .onDelete { offsets in
                            Haptics.light()
                            player.removeFromManualQueue(at: offsets)
                        }
                    }
                } header: {
                    HStack {
                        Text(player.manualQueue.isEmpty ? "Up Next Queue" : "Your Queue (\(player.manualQueue.count))")
                        Spacer()
                        if !player.manualQueue.isEmpty {
                            Button("Clear") {
                                Haptics.light()
                                player.clearManualQueue()
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ResonancePalette.amber)
                            .textCase(nil)
                        }
                    }
                } footer: {
                    if !player.manualQueue.isEmpty {
                        Text("Drag episodes to reorder or swipe left to remove.")
                    }
                }

                // Section 3: Auto-Continuing Lineup
                let continuing = player.autoUpNextPreview(limit: 12)
                if !continuing.isEmpty {
                    Section {
                        Toggle("Auto-Play Next Episode", isOn: $player.autoNextEnabled)
                            .tint(ResonancePalette.cyan)
                            .listRowBackground(ResonancePalette.card)

                        Toggle("Skip Already-Listened Episodes", isOn: $player.skipListenedEnabled)
                            .tint(ResonancePalette.emerald)
                            .listRowBackground(ResonancePalette.card)

                        if player.autoNextEnabled {
                            ForEach(continuing) { ep in
                                HStack(spacing: 11) {
                                    Button {
                                        Haptics.light()
                                        player.loadEpisode(ep, autoPlay: true)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 11) {
                                            EpisodeCoverArtwork(
                                                hubSlug: ep.primaryHub,
                                                urlString: ep.coverUrl,
                                                accent: Color(hex: ep.accentHex),
                                                size: 40,
                                                cornerRadius: 8
                                            )
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(ep.splitTitle.headline)
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                Text("\(ep.channelTitle) · \(ep.formattedDuration)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Haptics.success()
                                        player.setPlayCount(1, for: ep.driveId)
                                    } label: {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(ResonancePalette.emerald)
                                            .frame(width: 30, height: 30)
                                            .background(ResonancePalette.emerald.opacity(0.14))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Mark as Listened")

                                    Button {
                                        Haptics.light()
                                        player.playNext(ep)
                                    } label: {
                                        Image(systemName: "text.insert")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(ResonancePalette.cyan)
                                            .frame(width: 30, height: 30)
                                            .background(ResonancePalette.cyan.opacity(0.14))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Play Next")
                                }
                                .listRowBackground(ResonancePalette.card)
                            }
                        }
                    } header: {
                        Text("Continuing After Queue")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(ResonancePalette.background)
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !player.manualQueue.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        EditButton()
                            .foregroundStyle(ResonancePalette.cyan)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(ResonancePalette.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
