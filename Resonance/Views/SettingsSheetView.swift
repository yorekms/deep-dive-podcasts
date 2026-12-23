import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    @Environment(\.dismiss) private var dismiss

    @State private var clearedPrebufferMessage: Bool = false

    private var appVersionLabel: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "11"
        return "Version \(ver) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Skip Back", selection: $player.skipBackwardSeconds) {
                        ForEach(AudioPlayerEngine.skipBackwardOptions, id: \.self) { sec in
                            Text("\(sec) seconds").tag(sec)
                        }
                    }

                    Picker("Skip Forward", selection: $player.skipForwardSeconds) {
                        ForEach(AudioPlayerEngine.skipForwardOptions, id: \.self) { sec in
                            Text("\(sec) seconds").tag(sec)
                        }
                    }

                    Picker("Pause Between Episodes", selection: $player.interEpisodePauseSeconds) {
                        ForEach(AudioPlayerEngine.interEpisodePauseOptions, id: \.self) { gap in
                            Text(gap == 0 ? "None (Instant)" : String(format: "%g seconds", gap)).tag(gap)
                        }
                    }

                    Toggle("Auto-Play Next Episode", isOn: $player.autoNextEnabled)

                    Toggle("Skip Already-Listened Episodes", isOn: $player.skipListenedEnabled)

                    Toggle("Smart Resume", isOn: $player.smartResumeEnabled)
                } header: {
                    Text("Playback")
                } footer: {
                    Text("Skip Already-Listened automatically jumps over episodes marked as Listened during Auto-Next and Next (explicit Play Next queue items still play). Smart Resume steps back 3 seconds after pausing for 5 minutes or longer.")
                }

                Section {
                    Toggle("Wi-Fi Only Downloads", isOn: $offline.wifiOnlyDownloads)
                    Toggle("Auto-Delete Played Downloads", isOn: $player.autoDeletePlayedDownloads)

                    HStack {
                        Text("Offline Episodes")
                        Spacer()
                        Text("\(offline.savedEpisodes.count) · \(offline.formattedTotalSize)")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Up-Next Buffer Cache")
                        Spacer()
                        Text(offline.formattedPrebufferSize)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Haptics.light()
                        offline.clearPrebufferCache(excluding: player.activeEpisode?.driveId)
                        clearedPrebufferMessage = true
                    } label: {
                        Label(
                            clearedPrebufferMessage ? "Buffer Cache Cleared" : "Clear Buffer Cache",
                            systemImage: clearedPrebufferMessage ? "checkmark.circle" : "trash"
                        )
                        .foregroundStyle(clearedPrebufferMessage ? ResonancePalette.emerald : ResonancePalette.cyan)
                    }
                } header: {
                    Text("Downloads & Storage")
                } footer: {
                    Text("Auto-Delete removes downloaded audio after you finish an episode and move on, freeing iPhone storage automatically.")
                }

                Section {
                    HStack {
                        Text("Deep Dive Catalog")
                        Spacer()
                        Text("\(catalog.episodes.count) episodes · \(catalog.channels.count) hubs")
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Haptics.light()
                        Task { await catalog.refreshCatalog() }
                    } label: {
                        HStack {
                            Label(catalog.isSyncing ? "Syncing Catalog..." : "Refresh Catalog Now", systemImage: "arrow.clockwise")
                            Spacer()
                            if catalog.isSyncing {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(catalog.isSyncing)
                } header: {
                    Text("Catalog")
                }

                Section {
                    HStack {
                        Text("Resonance")
                        Spacer()
                        Text(appVersionLabel)
                            .foregroundStyle(.secondary)
                    }
                    if let supportURL = URL(string: "https://yorekms.github.io/deep-dive-podcasts/resonance/support.html") {
                        Link(destination: supportURL) {
                            HStack {
                                Label("Support & FAQ", systemImage: "questionmark.circle")
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let privacyURL = URL(string: "https://yorekms.github.io/deep-dive-podcasts/resonance/privacy.html") {
                        Link(destination: privacyURL) {
                            HStack {
                                Label("Privacy Policy", systemImage: "hand.raised")
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("Deep Dive Podcast Network · Native 1080p Molecular Action Cinema (100 Films) & Powers of Ten (87 Zooms), Live 3D Molecular Cinema (168 Heroes & 80 nm Showcases, 100 Animated Mechanisms, 1,604-PDB Atlas), synchronized transcripts, primary literature citations, and Clinical Trials Atlas.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(ResonancePalette.background)
            .tint(ResonancePalette.cyan)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
